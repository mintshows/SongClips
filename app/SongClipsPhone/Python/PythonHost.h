// The C bridge between the iPhone app and the embedded Python (#203).
//
// This file is also the Swift bridging header of the iPhone target.
//
// Python runs yt-dlp. Python calls back into Swift through the built-in module `_songclips_host`:
//   eval_js(script) -> str     runs JavaScript in JavaScriptCore and returns what it logs
//   progress(job, json)        the download progress of a job
//   cancelled(job) -> bool     true when the user stopped the job
#ifndef PythonHost_h
#define PythonHost_h

#include <stdint.h>

/// Runs a script. Returns a malloc'd string, or NULL and a malloc'd `*error`.
typedef char *_Nullable (*sc_eval_js_fn)(const char *_Nonnull script, char *_Nullable *_Nullable error);
typedef void (*sc_progress_fn)(int64_t job, const char *_Nonnull json);
typedef int (*sc_cancelled_fn)(int64_t job);

/// Set the callbacks before sc_python_start.
void sc_python_set_callbacks(sc_eval_js_fn _Nonnull eval_js, sc_progress_fn _Nonnull progress,
                             sc_cancelled_fn _Nonnull cancelled);

/// Starts Python once. `home` holds lib/python3.x; `app` holds the app's Python files.
/// Returns 0, or -1 and a malloc'd `*error`. Later calls return 0 at once.
int sc_python_start(const char *_Nonnull home, const char *_Nonnull app, char *_Nullable *_Nullable error);

/// Calls `songclips_phone.<function>(argument)`, where the argument and the result are JSON text.
/// Returns a malloc'd string, or NULL and a malloc'd `*error`. Safe to call from any thread.
char *_Nullable sc_python_call(const char *_Nonnull function, const char *_Nonnull argument,
                               char *_Nullable *_Nullable error);

/// Frees a string that this bridge returned.
void sc_free(char *_Nullable text);

#endif
