#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /aiohttp
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/aiohttp/_cparser.pxd b/aiohttp/_cparser.pxd
index 903f35c45..3a427002d 100644
--- a/aiohttp/_cparser.pxd
+++ b/aiohttp/_cparser.pxd
@@ -67,7 +67,8 @@ cdef extern from "llhttp.h":
         HTTP_RESPONSE
 
     enum llhttp_method:
-        HTTP_CONNECT
+        HTTP_CONNECT,
+        HTTP_OPTIONS
 
     void llhttp_settings_init(llhttp_settings_t* settings)
     void llhttp_init(llhttp_t* parser, llhttp_type type,
diff --git a/aiohttp/_http_parser.pyx b/aiohttp/_http_parser.pyx
index 0fe6084e5..4660a0c90 100644
--- a/aiohttp/_http_parser.pyx
+++ b/aiohttp/_http_parser.pyx
@@ -722,12 +722,20 @@ cdef class HttpRequestParser(HttpParser):
             return
         self._path = self._buf.decode('utf-8', 'surrogateescape')
         try:
-            idx3 = len(self._path)
             if self._cparser.method == cparser.HTTP_CONNECT:
                 # authority-form,
                 # https://datatracker.ietf.org/doc/html/rfc7230#section-5.3.3
-                self._url = URL.build(authority=self._path, encoded=True)
-            elif idx3 > 1 and self._path[0] == '/':
+                try:
+                    self._url = URL.build(authority=self._path, encoded=True)
+                    host = self._url.raw_host
+                except ValueError:
+                    host = None
+                if host is None:
+                    raise InvalidURLError(
+                        self._path.encode(errors="surrogateescape")
+                        .decode("latin1")
+                    )
+            elif self._path[0] == '/':
                 # origin-form,
                 # https://datatracker.ietf.org/doc/html/rfc7230#section-5.3.1
                 idx1 = self._path.find("?")
@@ -758,10 +766,23 @@ cdef class HttpRequestParser(HttpParser):
                     fragment=fragment,
                     encoded=True,
                 )
+            elif self._path == '*' and self._cparser.method == cparser.HTTP_OPTIONS:
+                # asterisk-form,
+                self._url = URL(self._path, encoded=True)
             else:
                 # absolute-form for proxy maybe,
                 # https://datatracker.ietf.org/doc/html/rfc7230#section-5.3.2
-                self._url = URL(self._path, encoded=True)
+                try:
+                    self._url = URL(self._path, encoded=True)
+                    host = self._url.raw_host
+                except ValueError:
+                    host = None
+                # https://www.rfc-editor.org/rfc/rfc9110#section-4.2.1-4
+                if host is None:
+                    raise InvalidURLError(
+                        self._path.encode(errors="surrogateescape")
+                        .decode("latin1")
+                    )
         finally:
             PyByteArray_Resize(self._buf, 0)
 
diff --git a/aiohttp/_websocket/reader_c.pxd b/aiohttp/_websocket/reader_c.pxd
index 5aa067fa2..62ce3867d 100644
--- a/aiohttp/_websocket/reader_c.pxd
+++ b/aiohttp/_websocket/reader_c.pxd
@@ -107,6 +107,7 @@ cdef class WebSocketReader:
         has_mask=bint,
         fin=bint,
         had_fragments=Py_ssize_t,
+        partial_len=Py_ssize_t,
         payload_bytearray=bytearray,
     )
     cpdef void _feed_data(self, bytes data) except *
diff --git a/aiohttp/_websocket/reader_py.py b/aiohttp/_websocket/reader_py.py
index ff5a5b362..f70128258 100644
--- a/aiohttp/_websocket/reader_py.py
+++ b/aiohttp/_websocket/reader_py.py
@@ -6,7 +6,7 @@ from collections import deque
 from typing import Final
 
 from ..base_protocol import BaseProtocol
-from ..compression_utils import ZLibDecompressor
+from ..compression_utils import TooManyMembersError, ZLibDecompressor
 from ..helpers import _EXC_SENTINEL, set_exception
 from ..streams import EofStream
 from .helpers import UNPACK_CLOSE_CODE, UNPACK_LEN3, websocket_mask
@@ -240,14 +240,20 @@ class WebSocketReader:
                 # but internally buffer more data such that the payload is
                 # >max_length, so we return one extra byte and if we're able
                 # to do that, then the message is too big.
-                payload_merged = self._decompressobj.decompress_sync(
-                    assembled_payload + WS_DEFLATE_TRAILING,
-                    (
-                        self._max_msg_size + 1
-                        if self._max_msg_size
-                        else self._max_msg_size
-                    ),
-                )
+                try:
+                    payload_merged = self._decompressobj.decompress_sync(
+                        assembled_payload + WS_DEFLATE_TRAILING,
+                        (
+                            self._max_msg_size + 1
+                            if self._max_msg_size
+                            else self._max_msg_size
+                        ),
+                    )
+                except TooManyMembersError as exc:
+                    raise WebSocketError(
+                        WSCloseCode.MESSAGE_TOO_BIG,
+                        "Compressed message has too many deflate members",
+                    ) from exc
                 if self._max_msg_size and len(payload_merged) > self._max_msg_size:
                     raise WebSocketError(
                         WSCloseCode.MESSAGE_TOO_BIG,
@@ -440,11 +446,14 @@ class WebSocketReader:
                     OP_CODE_BINARY,
                     OP_CODE_CONTINUATION,
                 }:
-                    projected_size = self._payload_bytes_to_read + len(self._partial)
-                    if projected_size >= self._max_msg_size:
+                    # partial_len declared in reader_c.pxd to keep it in C.
+                    partial_len = len(self._partial)
+                    # payload_bytes_to_read is a signed 64-bit C value,
+                    # use subtraction here to avoid an integer overflow.
+                    if self._payload_bytes_to_read >= self._max_msg_size - partial_len:
                         raise WebSocketError(
                             WSCloseCode.MESSAGE_TOO_BIG,
-                            f"Message size {projected_size} "
+                            f"Message size {int(self._payload_bytes_to_read) + partial_len} "
                             f"exceeds limit {self._max_msg_size}",
                         )
 
diff --git a/aiohttp/abc.py b/aiohttp/abc.py
index b67287318..74ca7216e 100644
--- a/aiohttp/abc.py
+++ b/aiohttp/abc.py
@@ -181,7 +181,7 @@ class AbstractCookieJar(Sized, IterableBase):
 
     @property
     @abstractmethod
-    def host_only_cookies(self) -> frozenset[tuple[str, str]]:
+    def host_only_cookies(self) -> frozenset[tuple[str, str, str]]:
         """Return the host-only cookies stored in this jar."""
 
     @abstractmethod
diff --git a/aiohttp/client.py b/aiohttp/client.py
index 12f236d6c..df9fbd8c9 100644
--- a/aiohttp/client.py
+++ b/aiohttp/client.py
@@ -697,6 +697,7 @@ class ClientSession:
 
         timer = tm.timer()
         req: ClientRequest | None = None
+        resp: ClientResponse | None = None
         try:
             with timer:
                 # https://www.rfc-editor.org/rfc/rfc9112.html#name-retrying-requests
@@ -1020,6 +1021,10 @@ class ClientSession:
                 handle.cancel()
                 handle = None
 
+            if resp is not None:
+                # A failure occurred after the response was received.
+                resp.close()
+
             if req is not None and req._body is not None:
                 await req._body.close()
 
diff --git a/aiohttp/compression_utils.py b/aiohttp/compression_utils.py
index 9313d21e0..a492e7d5c 100644
--- a/aiohttp/compression_utils.py
+++ b/aiohttp/compression_utils.py
@@ -3,7 +3,7 @@ import sys
 import zlib
 from abc import ABC, abstractmethod
 from concurrent.futures import Executor
-from typing import Any, Final, Protocol, TypedDict, cast
+from typing import Any, Final, Generic, Protocol, TypedDict, TypeVar, cast
 
 if sys.version_info >= (3, 12):
     from collections.abc import Buffer
@@ -39,6 +39,21 @@ MAX_SYNC_CHUNK_SIZE = 4096
 ZLIB_MAX_LENGTH_UNLIMITED = 0  # zlib uses 0 to mean unlimited
 ZSTD_MAX_LENGTH_UNLIMITED = -1  # zstd uses -1 to mean unlimited
 
+# Concatenated members are decoded through a window that starts small and
+# doubles. A fresh decompressor copies everything past the member it decodes
+# into unused_data, so handing it the whole remaining buffer at every boundary
+# is quadratic over a stream of small members.
+MEMBER_WINDOW_MIN = 64
+MEMBER_WINDOW_MAX = 65536
+
+# Cap on concatenated members decoded in one call. Real payloads are unlikely
+# to have more than a few members.
+MAX_DECOMPRESS_MEMBERS = 1024
+
+
+class TooManyMembersError(ValueError):
+    """A stream concatenated more members than the caller allows."""
+
 
 class ZLibCompressObjProtocol(Protocol):
     def compress(self, data: Buffer) -> bytes: ...
@@ -155,6 +170,19 @@ def encoding_to_mode(
     return -ZLibBackend.MAX_WBITS if suppress_deflate_header else ZLibBackend.MAX_WBITS
 
 
+class MemberDecompressObjProtocol(Protocol):
+    def decompress(self, data: Buffer, max_length: int = ...) -> bytes: ...
+
+    @property
+    def eof(self) -> bool: ...
+
+    @property
+    def unused_data(self) -> bytes: ...
+
+
+_DecompressObjT = TypeVar("_DecompressObjT", bound=MemberDecompressObjProtocol)
+
+
 class DecompressionBaseHandler(ABC):
     def __init__(
         self,
@@ -190,6 +218,73 @@ class DecompressionBaseHandler(ABC):
         """Return True if more output is available by passing b""."""
 
 
+class ConcatDecompressionHandler(DecompressionBaseHandler, Generic[_DecompressObjT]):
+    """Handler for a codec whose streams may concatenate independent members.
+
+    Concatenated gzip/deflate members and multi-frame zstd
+    (https://datatracker.ietf.org/doc/html/rfc8878#section-3.1.1) decode the
+    same way: a decompressor handles one member, then flags eof and leaves the
+    rest of the input in unused_data, so every member after it needs a fresh
+    one.
+    """
+
+    # Sentinel this codec's decompress() takes to mean "no output limit".
+    _unlimited: int
+    _decompressor: _DecompressObjT
+    # Input a max_length-capped walk stopped short of, fed back on the next call.
+    _pending_unused_data: bytes | None = None
+
+    @abstractmethod
+    def _new_decompressor(self) -> _DecompressObjT:
+        """Return a decompressor for the next member."""
+
+    def _decompress_members(self, first: bytes, max_length: int) -> bytes:
+        """Decode the members following the one ``first`` came from."""
+        remaining = memoryview(self._decompressor.unused_data)
+        parts = [first]
+        produced = len(first)
+        pos = 0
+        window = MEMBER_WINDOW_MIN
+        budget = max_length
+        members = 1
+
+        while pos < len(remaining):
+            if self._decompressor.eof:
+                members += 1
+                if members > MAX_DECOMPRESS_MEMBERS:
+                    raise TooManyMembersError(
+                        f"Compressed stream has more than "
+                        f"{MAX_DECOMPRESS_MEMBERS} members"
+                    )
+                # Replace the spent decompressor before the budget check below
+                # can break out of the loop: it still lists these bytes in its
+                # unused_data and would hand them back on the next call.
+                self._decompressor = self._new_decompressor()
+                window = MEMBER_WINDOW_MIN
+            if max_length != self._unlimited:
+                budget = max_length - produced
+                if budget <= 0:
+                    self._pending_unused_data = bytes(remaining[pos:])
+                    break
+
+            end = min(pos + window, len(remaining))
+            chunk = self._decompressor.decompress(remaining[pos:end], budget)
+            if chunk:
+                parts.append(chunk)
+                produced += len(chunk)
+
+            if self._decompressor.eof:
+                pos = end - len(self._decompressor.unused_data)
+            else:
+                pos = end
+                # Doubling the window on each iteration avoids too many calls
+                # when a large member is present, while protecting us from
+                # quadratic usage when members are of window+1 length.
+                window = min(window * 2, MEMBER_WINDOW_MAX)
+
+        return b"".join(parts)
+
+
 class ZLibCompressor:
     def __init__(
         self,
@@ -265,7 +360,9 @@ class ZLibCompressor:
         )
 
 
-class ZLibDecompressor(DecompressionBaseHandler):
+class ZLibDecompressor(ConcatDecompressionHandler[ZLibDecompressObjProtocol]):
+    _unlimited = ZLIB_MAX_LENGTH_UNLIMITED
+
     def __init__(
         self,
         encoding: str | None = None,
@@ -276,9 +373,11 @@ class ZLibDecompressor(DecompressionBaseHandler):
         super().__init__(executor=executor, max_sync_chunk_size=max_sync_chunk_size)
         self._mode = encoding_to_mode(encoding, suppress_deflate_header)
         self._zlib_backend: Final = ZLibBackendWrapper(ZLibBackend._zlib_backend)
-        self._decompressor = self._zlib_backend.decompressobj(wbits=self._mode)
+        self._decompressor = self._new_decompressor()
         self._last_empty = False
-        self._pending_unused_data: bytes | None = None
+
+    def _new_decompressor(self) -> ZLibDecompressObjProtocol:
+        return self._zlib_backend.decompressobj(wbits=self._mode)
 
     def decompress_sync(
         self, data: Buffer, max_length: int = ZLIB_MAX_LENGTH_UNLIMITED
@@ -289,30 +388,20 @@ class ZLibDecompressor(DecompressionBaseHandler):
         result = self._decompressor.decompress(
             self._decompressor.unconsumed_tail + data, max_length
         )
+
+        # Concatenated gzip/deflate stream: decode the members after this one.
+        if self._decompressor.eof and self._decompressor.unused_data:
+            result = self._decompress_members(result, max_length)
+
         # Only way to know that isal has no further data is checking we get no output
         self._last_empty = result == b""
 
-        # Handle concatenated gzip/deflate streams (multi-member).
-        # After a member ends, unused_data holds the start of the next member.
-        # Create a fresh decompressor for each subsequent member.
-        while self._decompressor.eof and self._decompressor.unused_data:
-            unused = self._decompressor.unused_data
-            self._decompressor = self._zlib_backend.decompressobj(wbits=self._mode)
-            if max_length != ZLIB_MAX_LENGTH_UNLIMITED:
-                max_length -= len(result)
-                if max_length <= 0:
-                    self._pending_unused_data = unused
-                    break
-            chunk = self._decompressor.decompress(unused, max_length)
-            self._last_empty = chunk == b""
-            result += chunk
-
         # Member ended exactly at chunk boundary — no unused_data, but the
         # next feed_data() call would fail on the spent decompressor.
         # Only reset for gzip; deflate's feed_eof() relies on eof=True to
         # confirm the stream is complete.
         if self._decompressor.eof and self._mode > self._zlib_backend.MAX_WBITS:
-            self._decompressor = self._zlib_backend.decompressobj(wbits=self._mode)
+            self._decompressor = self._new_decompressor()
 
         return result
 
@@ -384,7 +473,9 @@ class BrotliDecompressor(DecompressionBaseHandler):
         return not self._obj.is_finished() and not self._last_empty
 
 
-class ZSTDDecompressor(DecompressionBaseHandler):
+class ZSTDDecompressor(ConcatDecompressionHandler["ZstdDecompressor"]):
+    _unlimited = ZSTD_MAX_LENGTH_UNLIMITED
+
     def __init__(
         self,
         executor: Executor | None = None,
@@ -395,9 +486,11 @@ class ZSTDDecompressor(DecompressionBaseHandler):
                 "The zstd decompression is not available. "
                 "Please install `backports.zstd` module"
             )
-        self._obj = ZstdDecompressor()
-        self._pending_unused_data: bytes | None = None
         super().__init__(executor=executor, max_sync_chunk_size=max_sync_chunk_size)
+        self._decompressor = self._new_decompressor()
+
+    def _new_decompressor(self) -> "ZstdDecompressor":
+        return ZstdDecompressor()
 
     def decompress_sync(
         self, data: Buffer, max_length: int = ZLIB_MAX_LENGTH_UNLIMITED
@@ -412,28 +505,17 @@ class ZSTDDecompressor(DecompressionBaseHandler):
         if self._pending_unused_data is not None:
             data = self._pending_unused_data + data
             self._pending_unused_data = None
-        result = self._obj.decompress(data, zstd_max_length)
-
-        # Handle multi-frame zstd streams.
-        # https://datatracker.ietf.org/doc/html/rfc8878#section-3.1.1
-        # ZstdDecompressor handles one frame only. When a frame ends,
-        # eof becomes True and any trailing data goes to unused_data.
-        # We create a fresh decompressor to continue with the next frame.
-        while self._obj.eof and self._obj.unused_data:
-            unused_data = self._obj.unused_data
-            self._obj = ZstdDecompressor()
-            if zstd_max_length != ZSTD_MAX_LENGTH_UNLIMITED:
-                zstd_max_length -= len(result)
-                if zstd_max_length <= 0:
-                    self._pending_unused_data = unused_data
-                    break
-            result += self._obj.decompress(unused_data, zstd_max_length)
+        result = self._decompressor.decompress(data, zstd_max_length)
+
+        # Concatenated zstd stream: decode the frames after this one.
+        if self._decompressor.eof and self._decompressor.unused_data:
+            result = self._decompress_members(result, zstd_max_length)
 
         # Frame ended exactly at chunk boundary — no unused_data, but the
         # next feed_data() call would fail on the spent decompressor.
         # Prepare a fresh one for the next chunk.
-        if self._obj.eof:
-            self._obj = ZstdDecompressor()
+        if self._decompressor.eof:
+            self._decompressor = self._new_decompressor()
 
         return result
 
@@ -443,5 +525,5 @@ class ZSTDDecompressor(DecompressionBaseHandler):
     @property
     def data_available(self) -> bool:
         return (
-            not self._obj.needs_input and not self._obj.eof
+            not self._decompressor.needs_input and not self._decompressor.eof
         ) or self._pending_unused_data is not None
diff --git a/aiohttp/cookiejar.py b/aiohttp/cookiejar.py
index 2b9722470..1af02144e 100644
--- a/aiohttp/cookiejar.py
+++ b/aiohttp/cookiejar.py
@@ -134,7 +134,8 @@ class CookieJar(AbstractCookieJar):
         self._morsel_cache: defaultdict[tuple[str, str], dict[str, Morsel[str]]] = (
             defaultdict(dict)
         )
-        self._host_only_cookies: set[tuple[str, str]] = set()
+        # Cookie identity is (domain, path, name).
+        self._host_only_cookies: set[tuple[str, str, str]] = set()
         self._unsafe = unsafe
         self._quote_cookie = quote_cookie
         if treat_as_secure_origin is None:
@@ -166,7 +167,7 @@ class CookieJar(AbstractCookieJar):
         return MappingProxyType(self._cookies)
 
     @property
-    def host_only_cookies(self) -> frozenset[tuple[str, str]]:
+    def host_only_cookies(self) -> frozenset[tuple[str, str, str]]:
         """Return the host-only cookies stored in this jar."""
         return frozenset(self._host_only_cookies)
 
@@ -195,7 +196,7 @@ class CookieJar(AbstractCookieJar):
                     if attr_val:
                         morsel_data[attr] = attr_val
                 # Persist or it reloads as a domain cookie and leaks to subdomains.
-                if (domain, name) in self._host_only_cookies:
+                if (domain, path, name) in self._host_only_cookies:
                     morsel_data["host_only"] = True
                 if (exp := self._expirations.get((domain, path, name))) is not None:
                     morsel_data["expires_timestamp"] = exp
@@ -358,7 +359,7 @@ class CookieJar(AbstractCookieJar):
 
     def _delete_cookies(self, to_del: list[tuple[str, str, str]]) -> None:
         for domain, path, name in to_del:
-            self._host_only_cookies.discard((domain, name))
+            self._host_only_cookies.discard((domain, path, name))
             self._cookies[(domain, path)].pop(name, None)
             self._morsel_cache[(domain, path)].pop(name, None)
             self._expirations.pop((domain, path, name), None)
@@ -395,18 +396,12 @@ class CookieJar(AbstractCookieJar):
                 domain = ""
                 del cookie["domain"]
 
-            if not domain and hostname is not None:
-                # Set the cookie's domain to the response hostname
-                # and set its host-only-flag
-                self._host_only_cookies.add((hostname, name))
-                domain = cookie["domain"] = hostname
-
             if domain and domain[0] == ".":
                 # Remove leading dot
                 domain = domain[1:]
                 cookie["domain"] = domain
 
-            if hostname and not self._is_domain_match(domain, hostname):
+            if domain and hostname and not self._is_domain_match(domain, hostname):
                 # Setting cookies for different domains is not allowed
                 continue
 
@@ -422,10 +417,26 @@ class CookieJar(AbstractCookieJar):
                 cookie["path"] = path
             path = path.rstrip("/")
 
+            if not domain and hostname is not None:
+                self._host_only_cookies.add((hostname, path, name))
+                domain = cookie["domain"] = hostname
+            else:
+                # A cookie with an explicit Domain attribute replaces any
+                # host-only cookie with the same (domain, path, name) identity.
+                self._host_only_cookies.discard((domain, path, name))
+
             if max_age := cookie["max-age"]:
                 try:
                     delta_seconds = int(max_age)
-                    max_age_expiration = min(time.time() + delta_seconds, self.MAX_TIME)
+                    # https://datatracker.ietf.org/doc/html/rfc6265#section-5.2.2
+                    if delta_seconds <= 0:
+                        max_age_expiration = 0.0
+                    else:
+                        # Cap first to protect against OverflowError on next line.
+                        delta_seconds = min(delta_seconds, self.MAX_TIME)
+                        max_age_expiration = min(
+                            time.time() + delta_seconds, self.MAX_TIME
+                        )
                     self._expire_cookie(max_age_expiration, domain, path, name)
                 except ValueError:
                     cookie["max-age"] = ""
@@ -478,6 +489,9 @@ class CookieJar(AbstractCookieJar):
         # Send shared cookie
         key = ("", "")
         for c in self._cookies[key].values():
+            if is_not_secure and c["secure"]:
+                continue
+
             # Check cache first
             if c.key in self._morsel_cache[key]:
                 filtered[c.key] = self._morsel_cache[key][c.key]
@@ -511,7 +525,7 @@ class CookieJar(AbstractCookieJar):
             for name, cookie in self._cookies[p].items():
                 domain = cookie["domain"]
 
-                if (domain, name) in self._host_only_cookies and domain != hostname:
+                if domain != hostname and p + (name,) in self._host_only_cookies:
                     continue
 
                 # Skip edge case when the cookie has a trailing slash but request doesn't.
@@ -661,7 +675,7 @@ class DummyCookieJar(AbstractCookieJar):
         return MappingProxyType({})
 
     @property
-    def host_only_cookies(self) -> frozenset[tuple[str, str]]:
+    def host_only_cookies(self) -> frozenset[tuple[str, str, str]]:
         """Return an empty frozenset."""
         return frozenset()
 
diff --git a/aiohttp/http_parser.py b/aiohttp/http_parser.py
index 0c9fd086b..881c46c9c 100644
--- a/aiohttp/http_parser.py
+++ b/aiohttp/http_parser.py
@@ -371,6 +371,8 @@ class HttpParser(abc.ABC, Generic[_MsgT]):
                     # any preceding body is consumed before the next request
                     # line. Resumes via feed_data(b"") when the queue drains.
                     self._tail = data[start_pos:]
+                    # The remainder now lives in self._tail only. Don't return it.
+                    data = EMPTY
                     break
                 pos = data.find(SEP, start_pos)
                 # consume \r\n
@@ -433,8 +435,12 @@ class HttpParser(abc.ABC, Generic[_MsgT]):
 
                         assert self.protocol is not None
                         # calculate payload
+                        # https://www.rfc-editor.org/info/rfc9112/#name-message-body-length
+                        # https://www.rfc-editor.org/info/rfc9110/#section-9.3.1-6
+                        # EMPTY_BODY_METHODS should only apply to responses.
+                        # self.method is None on request parser.
                         empty_body = code in EMPTY_BODY_STATUS_CODES or bool(
-                            method and method in EMPTY_BODY_METHODS
+                            self.method and self.method in EMPTY_BODY_METHODS
                         )
                         if not empty_body and (
                             (length is not None and length > 0) or msg.chunked
@@ -685,7 +691,18 @@ class HttpRequestParser(HttpParser[RawRequestMessage]):
         if method == "CONNECT":
             # authority-form,
             # https://datatracker.ietf.org/doc/html/rfc7230#section-5.3.3
-            url = URL.build(authority=path, encoded=True)
+            try:
+                url = URL.build(authority=path, encoded=True)
+                host = url.raw_host
+            except ValueError:
+                # Duplicated so mypy understands that url must be defined below.
+                raise InvalidURLError(
+                    path.encode(errors="surrogateescape").decode("latin1")
+                )
+            if host is None:
+                raise InvalidURLError(
+                    path.encode(errors="surrogateescape").decode("latin1")
+                )
         elif path.startswith("/"):
             # origin-form,
             # https://datatracker.ietf.org/doc/html/rfc7230#section-5.3.1
@@ -708,9 +725,16 @@ class HttpRequestParser(HttpParser[RawRequestMessage]):
         else:
             # absolute-form for proxy maybe,
             # https://datatracker.ietf.org/doc/html/rfc7230#section-5.3.2
-            url = URL(path, encoded=True)
-            if url.scheme == "":
-                # not absolute-form
+            try:
+                url = URL(path, encoded=True)
+                host = url.raw_host
+            except ValueError:
+                # Duplicated so mypy understands that url must be defined below.
+                raise InvalidURLError(
+                    path.encode(errors="surrogateescape").decode("latin1")
+                )
+            # https://www.rfc-editor.org/rfc/rfc9110#section-4.2.1-4
+            if host is None:
                 raise InvalidURLError(
                     path.encode(errors="surrogateescape").decode("latin1")
                 )
diff --git a/aiohttp/multipart.py b/aiohttp/multipart.py
index b5b87f71d..b7b89ac4e 100644
--- a/aiohttp/multipart.py
+++ b/aiohttp/multipart.py
@@ -61,6 +61,13 @@ __all__ = (
 )
 
 
+# The base64 alphabet plus the padding character.
+_BASE64_CHARS = frozenset(
+    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/="
+)
+_NON_BASE64_BYTES = bytes(b for b in range(256) if b not in _BASE64_CHARS)
+
+
 if TYPE_CHECKING:
     from .client_reqrep import ClientResponse
 
@@ -302,6 +309,7 @@ class BodyPartReader:
             raise ValueError(f"invalid Content-Length: {length!r}")
         self._length = int(length) if length is not None else None
         self._read_bytes = 0
+        self._b64_carry = b""
         self._unread: deque[bytes] = deque()
         self._prev_chunk: bytes | None = None
         self._content_eof = 0
@@ -355,43 +363,59 @@ class BodyPartReader:
         """
         if self._at_eof:
             return b""
+        carry = self._b64_carry
+        want = size - len(carry)
+        if carry:
+            self._b64_carry = b""
+            want = max(want, self._boundary_len)
         if self._length:
-            chunk = await self._read_chunk_from_length(size)
+            fresh = await self._read_chunk_from_length(want)
         else:
-            chunk = await self._read_chunk_from_stream(size)
+            fresh = await self._read_chunk_from_stream(want)
+        chunk = carry + fresh
+        self._read_bytes += len(fresh)
 
-        # For the case of base64 data, we must read a fragment of size with a
-        # remainder of 0 by dividing by 4 for string without symbols \n or \r
+        # base64 decodes in quartets and every chunk is decoded on its own, so
+        # a chunk should not end mid-quartet.
         encoding = self.headers.get(CONTENT_TRANSFER_ENCODING)
         if encoding and encoding.lower() == "base64":
-            stripped_chunk = b"".join(chunk.split())
-            remainder = len(stripped_chunk) % 4
-
-            while remainder != 0 and not self.at_eof():
-                over_chunk_size = 4 - remainder
-                over_chunk = b""
-
-                if self._prev_chunk:
-                    over_chunk = self._prev_chunk[:over_chunk_size]
-                    self._prev_chunk = self._prev_chunk[len(over_chunk) :]
-
-                if len(over_chunk) != over_chunk_size:
-                    over_chunk += await self._content.read(4 - len(over_chunk))
+            chunk = self._align_base64_chunk(chunk, len(carry) + want)
 
-                if not over_chunk:
-                    self._at_eof = True
-
-                stripped_chunk += b"".join(over_chunk.split())
-                chunk += over_chunk
-                remainder = len(stripped_chunk) % 4
-
-        self._read_bytes += len(chunk)
         if self._read_bytes == self._length:
             self._at_eof = True
         if self._at_eof and await self._content.readline() != b"\r\n":
             raise ValueError("Reader did not read all the data or it is malformed")
         return chunk
 
+    def _align_base64_chunk(self, chunk: bytes, size: int) -> bytes:
+        at_end = self._at_eof or (
+            self._length is not None and self._read_bytes >= self._length
+        )
+        if not at_end and len(chunk) > size:
+            self._b64_carry = chunk[size:]
+            chunk = chunk[:size]
+
+        remainder = len(chunk.translate(None, _NON_BASE64_BYTES)) % 4
+        if not remainder or at_end:
+            return chunk
+
+        # Walk back over the trailing partial quartet and carry it into the
+        # next chunk.
+        cut = len(chunk)
+        left = remainder
+        while left:
+            cut -= 1
+            if chunk[cut] in _BASE64_CHARS:
+                left -= 1
+        if not cut:
+            # No whole quartet to hand back, and carrying the lot would make
+            # no progress: the caller asked for this many bytes, and a part
+            # that holds no quartet within them holds none to give.
+            return chunk
+
+        self._b64_carry = chunk[cut:] + self._b64_carry
+        return chunk[:cut]
+
     async def _read_chunk_from_length(self, size: int) -> bytes:
         # Reads body part content chunk of the specified size.
         # The body part must has Content-Length header with proper value.
diff --git a/aiohttp/web_protocol.py b/aiohttp/web_protocol.py
index f1b384434..0fa9c26ac 100644
--- a/aiohttp/web_protocol.py
+++ b/aiohttp/web_protocol.py
@@ -774,6 +774,12 @@ class RequestHandler(BaseProtocol):
                 for msg, payload in messages:
                     self._request_count += 1
                     self._messages.append((msg, payload))
+                # Pause the transport, like in data_received().
+                if (
+                    not self._msg_queue_paused
+                    and len(self._messages) >= self._max_msg_queue_size
+                ):
+                    self._pause_msg_queue_reading()
                 # This shouldn't be possible. If a future refactor results in this
                 # failing, then the code may need to be updated to set the waiter.
                 assert self._waiter is None
diff --git a/aiohttp/web_request.py b/aiohttp/web_request.py
index ca925e2ac..5f6c92333 100644
--- a/aiohttp/web_request.py
+++ b/aiohttp/web_request.py
@@ -3,13 +3,13 @@ import datetime
 import io
 import re
 import string
-import tempfile
+import sys
 import types
 import warnings
 from collections.abc import Iterator, Mapping, MutableMapping
 from re import Pattern
 from types import MappingProxyType
-from typing import TYPE_CHECKING, Any, Final, Optional, TypeVar, cast, overload
+from typing import IO, TYPE_CHECKING, Any, Final, Optional, TypeVar, cast, overload
 from urllib.parse import parse_qsl
 
 import attr
@@ -54,6 +54,30 @@ from .typedefs import (
 from .web_exceptions import HTTPRequestEntityTooLarge, NotAppKeyWarning
 from .web_response import StreamResponse
 
+if sys.version_info >= (3, 11):
+    from tempfile import SpooledTemporaryFile
+else:
+    import tempfile
+
+    class SpooledTemporaryFile(tempfile.SpooledTemporaryFile[bytes], io.IOBase):
+        """Make the spooled file satisfy the documented `FileField.file` type.
+
+        `tempfile.SpooledTemporaryFile` only became an `io.IOBase` subclass in
+        3.11 (python/cpython#70363), and never grew the three capability
+        predicates before then. Both underlying files (`io.BytesIO` before
+        rollover, a `w+b` temp file after) are readable, writable and seekable.
+        """
+
+        def readable(self) -> bool:
+            return True
+
+        def writable(self) -> bool:
+            return True
+
+        def seekable(self) -> bool:
+            return True
+
+
 __all__ = ("BaseRequest", "FileField", "Request")
 
 
@@ -66,11 +90,18 @@ if TYPE_CHECKING:
 _T = TypeVar("_T")
 
 
+# Multipart file parts are buffered in memory and only spilled to a temporary
+# file once they outgrow this size. A temp file per part would let a body made
+# of many tiny parts exhaust the process's file descriptors; spooling bounds
+# that at ``client_max_size // _FILE_SPOOL_MAX_SIZE`` descriptors per request.
+_FILE_SPOOL_MAX_SIZE: Final[int] = 1024**2
+
+
 @attr.s(auto_attribs=True, frozen=True, slots=True)
 class FileField:
     name: str
     filename: str
-    file: io.BufferedReader
+    file: IO[bytes]
     content_type: str
     headers: CIMultiDictProxy[str]
 
@@ -165,8 +196,14 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
         self._cache: dict[str, Any] = {}
         url = message.url
         if url.absolute:
+            if scheme is None and url.scheme:
+                # Absolute URL is peer-controlled, use the protocol.
+                scheme = "https" if protocol.ssl_context else "http"
             if scheme is not None:
+                # Authority-form (CONNECT) has no scheme: leave the target
+                # unchanged unless clone(scheme=...) overrides it.
                 url = url.with_scheme(scheme)
+                self._cache["scheme"] = scheme
             if host is not None:
                 url = url.with_host(host)
             # absolute URL is given,
@@ -174,7 +211,6 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
             # all other properties should be good
             self._cache["url"] = url
             self._cache["host"] = url.host
-            self._cache["scheme"] = url.scheme
             self._rel_url = url.relative()
         else:
             self._rel_url = url
@@ -754,8 +790,13 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
             multipart = await self.multipart()
             max_size = self._client_max_size
 
-            size = 0
+            payload = self._payload
             while (field := await multipart.next()) is not None:
+                # This check is needed for empty payloads, which still add
+                # overhead without entering the loop and the check below.
+                if 0 < max_size < payload.total_bytes:
+                    raise HTTPRequestEntityTooLarge(max_size)
+
                 field_ct = field.headers.get(hdrs.CONTENT_TYPE)
 
                 if isinstance(field, BodyPartReader):
@@ -767,20 +808,35 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
                     # present.
                     # https://tools.ietf.org/html/rfc7578#section-4.4
                     if field.filename:
-                        # store file in temp file
-                        tmp = await self._loop.run_in_executor(
-                            None, tempfile.TemporaryFile
-                        )
+                        tmp = SpooledTemporaryFile(_FILE_SPOOL_MAX_SIZE)
+                        # rolled means the temp file now uses the disk, at
+                        # which point we want to run in the executor.
+                        rolled = False
                         while chunk := await field.read_chunk(size=DEFAULT_CHUNK_SIZE):
+                            # Bounds one part, mid-read.
+                            if 0 < max_size < payload.total_bytes:
+                                if rolled:
+                                    await self._loop.run_in_executor(None, tmp.close)
+                                else:
+                                    tmp.close()
+                                raise HTTPRequestEntityTooLarge(max_size)
                             async for decoded_chunk in field.decode_iter(chunk):
-                                await self._loop.run_in_executor(
-                                    None, tmp.write, decoded_chunk
+                                # Update before writing, so we know if next
+                                # write is going to hit the disk.
+                                rolled = rolled or (
+                                    tmp.tell() + len(decoded_chunk)
+                                    > _FILE_SPOOL_MAX_SIZE
                                 )
-                                size += len(decoded_chunk)
-                                if 0 < max_size < size:
-                                    await self._loop.run_in_executor(None, tmp.close)
-                                    raise HTTPRequestEntityTooLarge(max_size)
-                        await self._loop.run_in_executor(None, tmp.seek, 0)
+                                if rolled:
+                                    await self._loop.run_in_executor(
+                                        None, tmp.write, decoded_chunk
+                                    )
+                                else:
+                                    tmp.write(decoded_chunk)
+                        if rolled:
+                            await self._loop.run_in_executor(None, tmp.seek, 0)
+                        else:
+                            tmp.seek(0)
 
                         if field_ct is None:
                             field_ct = "application/octet-stream"
@@ -788,7 +844,7 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
                         ff = FileField(
                             field.name,
                             field.filename,
-                            cast(io.BufferedReader, tmp),
+                            tmp,
                             field_ct,
                             field.headers,
                         )
@@ -797,8 +853,7 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
                         # deal with ordinary data
                         raw_data = bytearray()
                         while chunk := await field.read_chunk():
-                            size += len(chunk)
-                            if 0 < max_size < size:
+                            if 0 < max_size < payload.total_bytes:
                                 raise HTTPRequestEntityTooLarge(max_size)
                             raw_data.extend(chunk)
 
@@ -865,10 +920,7 @@ class BaseRequest(MutableMapping[str | RequestKey[Any], Any], HeadersMixin):
         if self._post is None or self.content_type != "multipart/form-data":
             return
 
-        # NOTE: Release file descriptors for the
-        # NOTE: `tempfile.Temporaryfile`-created `_io.BufferedRandom`
-        # NOTE: instances of files sent within multipart request body
-        # NOTE: via HTTP POST request.
+        # Release the temp files created within multipart request body.
         for file_name, file_field_object in self._post.items():
             if isinstance(file_field_object, FileField):
                 file_field_object.file.close()
CYBERSWEEP_FULL_FIX_EOF
