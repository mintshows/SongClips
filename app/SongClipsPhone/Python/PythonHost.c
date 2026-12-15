// The C bridge between the iPhone app and the embedded Python (#203). See PythonHost.h.
#include "PythonHost.h"

#include <Python/Python.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

static pthread_mutex_t start_lock = PTHREAD_MUTEX_INITIALIZER;
static int started = 0;
static char *start_error = NULL;
static sc_eval_js_fn host_eval_js = NULL;
static sc_progress_fn host_progress = NULL;
static sc_cancelled_fn host_cancelled = NULL;

static char *copy_text(const char *text) { return strdup(text ? text : ""); }

/// The current Python exception as text, then clears it. The caller holds the GIL.
/// It never calls PyErr_Print, because a SystemExit there would stop the app.
static char *python_error(void) {
    PyObject *exception = PyErr_GetRaisedException();
    if (!exception) return copy_text("Unknown Python error");
    PyObject *text = PyObject_Str(exception);
    const char *utf8 = text ? PyUnicode_AsUTF8(text) : NULL;
    PyObject *type_name = PyType_GetName(Py_TYPE(exception));
    const char *type_utf8 = type_name ? PyUnicode_AsUTF8(type_name) : NULL;
    size_t size = strlen(type_utf8 ? type_utf8 : "") + strlen(utf8 ? utf8 : "") + 3;
    char *out = malloc(size);
    snprintf(out, size, "%s: %s", type_utf8 ? type_utf8 : "Error", utf8 ? utf8 : "");
    Py_XDECREF(type_name);
    Py_XDECREF(text);
    Py_DECREF(exception);
    PyErr_Clear();
    return out;
}

// MARK: - The built-in module _songclips_host

static PyObject *host_module_eval_js(PyObject *self, PyObject *args) {
    const char *script;
    if (!PyArg_ParseTuple(args, "s", &script)) return NULL;
    char *error = NULL;
    char *result = NULL;
    // JavaScriptCore can take some time, so let other Python threads run.
    Py_BEGIN_ALLOW_THREADS
    result = host_eval_js ? host_eval_js(script, &error) : NULL;
    Py_END_ALLOW_THREADS
    if (!result) {
        PyErr_SetString(PyExc_RuntimeError, error ? error : "JavaScriptCore is not available");
        free(error);
        return NULL;
    }
    PyObject *value = PyUnicode_FromString(result);
    free(result);
    free(error);
    return value;
}

static PyObject *host_module_progress(PyObject *self, PyObject *args) {
    long long job;
    const char *json;
    if (!PyArg_ParseTuple(args, "Ls", &job, &json)) return NULL;
    if (host_progress) host_progress((int64_t)job, json);
    Py_RETURN_NONE;
}

static PyObject *host_module_cancelled(PyObject *self, PyObject *args) {
    long long job;
    if (!PyArg_ParseTuple(args, "L", &job)) return NULL;
    return PyBool_FromLong(host_cancelled ? host_cancelled((int64_t)job) : 0);
}

static PyMethodDef host_methods[] = {
    {"eval_js", host_module_eval_js, METH_VARARGS, "Runs JavaScript in JavaScriptCore; returns what it logs."},
    {"progress", host_module_progress, METH_VARARGS, "Reports the progress of a job as JSON text."},
    {"cancelled", host_module_cancelled, METH_VARARGS, "True when the user stopped the job."},
    {NULL, NULL, 0, NULL},
};

static struct PyModuleDef host_module = {
    PyModuleDef_HEAD_INIT, "_songclips_host", "Calls from Python into the Song Clips iPhone app.", -1, host_methods,
};

static PyObject *host_module_init(void) { return PyModule_Create(&host_module); }

// MARK: - Start and call

void sc_python_set_callbacks(sc_eval_js_fn eval_js, sc_progress_fn progress, sc_cancelled_fn cancelled) {
    host_eval_js = eval_js;
    host_progress = progress;
    host_cancelled = cancelled;
}

static int fail(PyStatus status, PyConfig *config, char **error) {
    if (error) *error = copy_text(status.err_msg ? status.err_msg : "Python cannot start");
    if (config) PyConfig_Clear(config);
    return -1;
}

static int start_locked(const char *home, const char *app, char **error) {
    if (PyImport_AppendInittab("_songclips_host", host_module_init) != 0) {
        if (error) *error = copy_text("Cannot add the _songclips_host module");
        return -1;
    }

    PyPreConfig preconfig;
    PyPreConfig_InitIsolatedConfig(&preconfig);
    preconfig.utf8_mode = 1;
    PyStatus status = Py_PreInitialize(&preconfig);
    if (PyStatus_Exception(status)) return fail(status, NULL, error);

    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.write_bytecode = 0;           // The app bundle is read-only.
    config.install_signal_handlers = 0;  // The app owns the signals.
    config.buffered_stdio = 0;
    config.use_system_logger = 1;        // print() goes to the system log.
    status = PyConfig_SetBytesString(&config, &config.home, home);
    if (PyStatus_Exception(status)) return fail(status, &config, error);
    status = PyConfig_Read(&config);
    if (PyStatus_Exception(status)) return fail(status, &config, error);
    status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) return fail(status, NULL, error);

    // The app's Python files come first on the path. Python computes the other paths from `home`.
    PyObject *path = PySys_GetObject("path");  // borrowed
    PyObject *entry = PyUnicode_FromString(app);
    if (!path || !entry || PyList_Insert(path, 0, entry) != 0) {
        Py_XDECREF(entry);
        if (error) *error = python_error();
        PyEval_SaveThread();
        return -1;
    }
    Py_DECREF(entry);

    // Import the app module now, so that a wrong bundle fails early and clearly.
    PyObject *module = PyImport_ImportModule("songclips_phone");
    if (!module) {
        if (error) *error = python_error();
        PyEval_SaveThread();
        return -1;
    }
    Py_DECREF(module);
    // This thread gives up the GIL. Each call takes it again with PyGILState_Ensure.
    PyEval_SaveThread();
    return 0;
}

int sc_python_start(const char *home, const char *app, char **error) {
    pthread_mutex_lock(&start_lock);
    int result = 0;
    if (start_error) {
        // Python can start only once in a process, so a failed start is final.
        if (error) *error = copy_text(start_error);
        result = -1;
    } else if (!started) {
        char *failure = NULL;
        result = start_locked(home, app, &failure);
        if (result == 0) {
            started = 1;
        } else {
            start_error = copy_text(failure ? failure : "Python cannot start");
            if (error) *error = copy_text(start_error);
        }
        free(failure);
    }
    pthread_mutex_unlock(&start_lock);
    return result;
}

char *sc_python_call(const char *function, const char *argument, char **error) {
    if (!started) {
        if (error) *error = copy_text("Python is not started");
        return NULL;
    }
    PyGILState_STATE gil = PyGILState_Ensure();
    char *out = NULL;
    PyObject *module = PyImport_ImportModule("songclips_phone");
    PyObject *callable = module ? PyObject_GetAttrString(module, function) : NULL;
    PyObject *result = callable ? PyObject_CallFunction(callable, "s", argument) : NULL;
    if (result && PyUnicode_Check(result)) {
        out = copy_text(PyUnicode_AsUTF8(result));
    } else if (result) {
        if (error) *error = copy_text("The Python function did not return text");
    } else if (error) {
        *error = python_error();
    } else {
        PyErr_Clear();
    }
    Py_XDECREF(result);
    Py_XDECREF(callable);
    Py_XDECREF(module);
    PyGILState_Release(gil);
    return out;
}

void sc_free(char *text) { free(text); }
