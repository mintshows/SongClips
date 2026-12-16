"""The Python side of the Song Clips iPhone app (#203).

The app calls yt-dlp through its Python API, because an iPhone app cannot start the yt-dlp
program. `run` takes the same arguments as the yt-dlp command line on the Mac, so the Swift code
can give the same arguments on both. With -J, it returns the same JSON that the program prints.

Each function takes and returns JSON text. PythonHost.c calls them.
"""

import hashlib
import json
import os
import re
import shutil
import ssl
import sys
import urllib.request
import zipfile

import _songclips_host as host

# The folder of a yt-dlp update from Settings (#213). The app sets it before Python starts.
_update_folder = os.environ.get('SONGCLIPS_YTDLP_UPDATE')
_update_error = None


def _load_update():
    """Puts the update first on the path. When it does not import, the app uses its own yt-dlp."""
    global _update_error
    if not _update_folder or not os.path.isdir(_update_folder):
        return
    sys.path.insert(0, _update_folder)
    try:
        import yt_dlp  # noqa: F401
        import yt_dlp_ejs  # noqa: F401
    except Exception as error:  # a bad update must not stop the app
        _update_error = f'{type(error).__name__}: {error}'
        sys.path.remove(_update_folder)
        for name in list(sys.modules):
            if name.split('.')[0] in ('yt_dlp', 'yt_dlp_ejs'):
                del sys.modules[name]


_load_update()

import yt_dlp  # noqa: E402
from yt_dlp.utils import DownloadCancelled, DownloadError

import songclips_jsc  # noqa: F401 (registers the JavaScriptCore challenge solver)

_cache_folder = None


def configure(argument: str) -> str:
    """Sets the cache folder. Returns the versions."""
    global _cache_folder
    _cache_folder = json.loads(argument)['cache']
    return json.dumps({
        'python': sys.version.split()[0],
        'yt_dlp': yt_dlp.version.__version__,
        'updated': bool(_update_folder) and os.path.abspath(yt_dlp.__file__).startswith(os.path.abspath(_update_folder)),
        'update_error': _update_error,
        'paths': sys.path,
    })


# MARK: Update


def _get(url: str) -> bytes:
    import certifi
    context = ssl.create_default_context(cafile=certifi.where())
    request = urllib.request.Request(url, headers={'User-Agent': 'SongClips'})
    with urllib.request.urlopen(request, context=context, timeout=60) as response:
        return response.read()


def _version_key(text: str):
    return tuple(int(part) for part in re.findall(r'\d+', text))


def _wheel(info: dict) -> dict:
    """The pure-Python wheel of a PyPI release."""
    for file in info['urls']:
        if file['packagetype'] == 'bdist_wheel' and file['filename'].endswith('-py3-none-any.whl'):
            return file
    raise RuntimeError(f"PyPI has no wheel for {info['info']['name']} {info['info']['version']}")


def _install(file: dict, target: str):
    data = _get(file['url'])
    if hashlib.sha256(data).hexdigest() != file['digests']['sha256']:
        raise RuntimeError(f"The download of {file['filename']} has the wrong checksum")
    path = os.path.join(target, file['filename'])
    with open(path, 'wb') as out:
        out.write(data)
    with zipfile.ZipFile(path) as wheel:
        wheel.extractall(target)
    os.remove(path)


def update_ytdlp(argument: str) -> str:
    """Gets the newest yt-dlp from PyPI, with the yt-dlp-ejs version that it needs.

    The argument is {"folder": path, "force": bool}. The update is used after the next start
    of the app, because Python cannot load yt-dlp again.
    """
    request = json.loads(argument)
    folder = request['folder']
    current = yt_dlp.version.__version__
    release = json.loads(_get('https://pypi.org/pypi/yt-dlp/json'))
    newest = release['info']['version']
    if _version_key(newest) <= _version_key(current) and not request.get('force'):
        return json.dumps({'status': 'current', 'version': current})

    wheels = [_wheel(release)]
    for requirement in release['info'].get('requires_dist') or []:
        match = re.match(r'^yt-dlp-ejs\s*==\s*([\w.]+)', requirement)
        if match:
            ejs = json.loads(_get(f'https://pypi.org/pypi/yt-dlp-ejs/{match.group(1)}/json'))
            wheels.append(_wheel(ejs))
            break

    new = folder + '.new'
    shutil.rmtree(new, ignore_errors=True)
    os.makedirs(new)
    try:
        for file in wheels:
            _install(file, new)
        if not os.path.isdir(os.path.join(new, 'yt_dlp')):
            raise RuntimeError('The yt-dlp wheel has no yt_dlp package')
        shutil.rmtree(folder, ignore_errors=True)
        os.rename(new, folder)
    except Exception:
        shutil.rmtree(new, ignore_errors=True)
        raise
    return json.dumps({'status': 'updated', 'version': newest,
                       'files': [file['filename'] for file in wheels]})


class _Log:
    """Keeps the yt-dlp messages, so that the app can show them."""

    def __init__(self):
        self.lines = []

    def debug(self, message):
        self.lines.append(message)

    def info(self, message):
        self.lines.append(message)

    def warning(self, message):
        self.lines.append(f'WARNING: {message}')

    def error(self, message):
        self.lines.append(message)


def run(argument: str) -> str:
    """Runs yt-dlp with command-line arguments.

    The argument is {"arguments": [...], "job": N}. The result is {"json": ..., "log": [...]}.
    With -J, "json" holds the info of the first link. Without -J, yt-dlp downloads.
    """
    request = json.loads(argument)
    job = int(request.get('job', 0))
    log = _Log()
    try:
        _, _, urls, options = yt_dlp.parse_options(request['arguments'])
    except SystemExit as error:  # yt-dlp stops this way when an argument is wrong
        raise ValueError(f'yt-dlp cannot use the arguments (code {error.code})') from None

    if not urls:
        raise ValueError('yt-dlp needs a link or a search')
    want_json = bool(options.pop('dump_single_json', False)) | bool(options.pop('forcejson', False))

    def progress(status):
        if host.cancelled(job):
            raise DownloadCancelled('Stopped')
        if status.get('status') == 'downloading':
            host.progress(job, json.dumps({
                'done': status.get('downloaded_bytes') or 0,
                'total': status.get('total_bytes') or status.get('total_bytes_estimate'),
            }))

    options.update({
        'logger': log,
        'progress_hooks': [progress],
        'noprogress': True,
        'js_runtimes': {},    # there are no runtime programs; songclips_jsc solves the challenges
        'fixup': 'never',     # the fixups need ffmpeg
        'cachedir': _cache_folder,
    })
    try:
        with yt_dlp.YoutubeDL(options) as ydl:
            if want_json:
                info = ydl.extract_info(urls[0], download=False)
                result = ydl.sanitize_info(info)
            else:
                ydl.download(urls)
                result = None
    except DownloadCancelled:
        raise
    except DownloadError as error:
        raise RuntimeError(_message(error, log)) from None
    return json.dumps({'json': result, 'log': log.lines})


def _message(error, log):
    """The error text, with the last log lines for the details."""
    text = str(error).removeprefix('ERROR: ')
    details = [line for line in log.lines[-8:] if line not in str(error)]
    return '\n'.join([text, *details]) if details else text
