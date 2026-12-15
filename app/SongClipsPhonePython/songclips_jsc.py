"""Solves the YouTube challenges with JavaScriptCore, which is part of iOS (#203).

yt-dlp needs a JavaScript runtime for YouTube. On the Mac, that is deno. An iPhone app cannot
start other programs, so this yt-dlp plugin gives the challenge script to JavaScriptCore in the
app, through `_songclips_host.eval_js`. The script comes from the yt-dlp-ejs package; yt-dlp
checks its version and its hash, as it does for deno.
"""

import _songclips_host as host
from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
from yt_dlp.extractor.youtube.jsc.provider import (
    JsChallengeProviderError,
    register_preference,
    register_provider,
)


@register_provider
class JavaScriptCoreJCP(EJSBaseJCP):
    PROVIDER_NAME = 'javascriptcore'
    JS_RUNTIME_NAME = 'javascriptcore'

    def is_available(self, /) -> bool:
        # The base class asks yt-dlp for a runtime program. JavaScriptCore is always in the app.
        return self._available

    def _run_js_runtime(self, stdin: str, /) -> str:
        try:
            return host.eval_js(stdin)
        except RuntimeError as error:
            raise JsChallengeProviderError(f'JavaScriptCore: {error}') from error


@register_preference(JavaScriptCoreJCP)
def preference(provider, requests) -> int:
    # Higher than all the built-in runtimes (deno is 1000).
    return 2000
