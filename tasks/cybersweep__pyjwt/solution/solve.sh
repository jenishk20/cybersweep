#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /pyjwt
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/jwt/algorithms.py b/jwt/algorithms.py
index f848397..851e703 100644
--- a/jwt/algorithms.py
+++ b/jwt/algorithms.py
@@ -33,6 +33,7 @@ from .utils import (
 )
 
 try:
+    from cryptography import x509
     from cryptography.exceptions import InvalidSignature, UnsupportedAlgorithm
     from cryptography.hazmat.backends import default_backend
     from cryptography.hazmat.primitives import hashes
@@ -72,6 +73,7 @@ try:
         NoEncryption,
         PrivateFormat,
         PublicFormat,
+        load_der_public_key,
         load_pem_private_key,
         load_pem_public_key,
         load_ssh_public_key,
@@ -322,13 +324,36 @@ class HMACAlgorithm(Algorithm):
     def __init__(self, hash_alg: HashlibHash) -> None:
         self.hash_alg = hash_alg
 
+    @staticmethod
+    def _is_der_key(key_bytes: bytes) -> bool:
+        if not has_crypto:
+            return False
+
+        try:
+            load_der_public_key(key_bytes)
+        except (TypeError, ValueError, UnsupportedAlgorithm):
+            pass
+        else:
+            return True
+
+        try:
+            x509.load_der_x509_certificate(key_bytes)
+        except (TypeError, ValueError, UnsupportedAlgorithm):
+            return False
+        else:
+            return True
+
     def prepare_key(self, key: str | bytes) -> bytes:
         key_bytes = force_bytes(key)
 
         if len(key_bytes) == 0:
             raise InvalidKeyError("HMAC key must not be empty.")
 
-        if is_pem_format(key_bytes) or is_ssh_key(key_bytes):
+        if (
+            is_pem_format(key_bytes)
+            or is_ssh_key(key_bytes)
+            or self._is_der_key(key_bytes)
+        ):
             raise InvalidKeyError(
                 "The specified key is an asymmetric key or x509 certificate and"
                 " should not be used as an HMAC secret."
@@ -391,7 +416,10 @@ class HMACAlgorithm(Algorithm):
         if obj.get("kty") != "oct":
             raise InvalidKeyError("Not an HMAC key")
 
-        return base64url_decode(obj["k"])
+        key_bytes = base64url_decode(obj["k"])
+        if len(key_bytes) == 0:
+            raise InvalidKeyError("HMAC key must not be empty.")
+        return key_bytes
 
     def check_key_length(self, key: bytes) -> str | None:
         min_length = self.hash_alg().digest_size
diff --git a/jwt/api_jwk.py b/jwt/api_jwk.py
index 4ae7cc3..5ee26b4 100644
--- a/jwt/api_jwk.py
+++ b/jwt/api_jwk.py
@@ -79,7 +79,12 @@ class PyJWK:
                 f"Unable to find an algorithm for key: {self._jwk_data}",
             ) from None
 
-        self.key = self.Algorithm.from_jwk(self._jwk_data)
+        try:
+            self.key = self.Algorithm.from_jwk(self._jwk_data)
+        except ValueError as error:
+            raise InvalidKeyError(
+                f"Unable to construct key from JWK: {error}"
+            ) from error
 
     @staticmethod
     def from_dict(obj: JWKDict, algorithm: str | None = None) -> PyJWK:
diff --git a/jwt/api_jws.py b/jwt/api_jws.py
index d8cee41..6213f33 100644
--- a/jwt/api_jws.py
+++ b/jwt/api_jws.py
@@ -28,6 +28,9 @@ if TYPE_CHECKING:
     from .types import SigOptions
 
 _ALGORITHM_UNSET = object()
+_BASE64URL_ALPHABET = (
+    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
+)
 
 
 class PyJWS:
@@ -315,6 +318,23 @@ class PyJWS:
 
         return headers
 
+    @staticmethod
+    def _decode_base64url_segment(segment: bytes, name: str) -> bytes:
+        if len(segment) % 4 == 1 or any(
+            character not in _BASE64URL_ALPHABET for character in segment
+        ):
+            raise DecodeError(f"Invalid {name} padding")
+
+        try:
+            decoded = base64url_decode(segment)
+        except (TypeError, binascii.Error) as err:
+            raise DecodeError(f"Invalid {name} padding") from err
+
+        if base64url_encode(decoded) != segment:
+            raise DecodeError(f"Invalid {name} padding")
+
+        return decoded
+
     def _load(self, jwt: str | bytes) -> tuple[bytes, bytes, dict[str, Any], bytes]:
         if isinstance(jwt, str):
             jwt = jwt.encode("utf-8")
@@ -328,10 +348,7 @@ class PyJWS:
         except ValueError as err:
             raise DecodeError("Not enough segments") from err
 
-        try:
-            header_data = base64url_decode(header_segment)
-        except (TypeError, binascii.Error) as err:
-            raise DecodeError("Invalid header padding") from err
+        header_data = self._decode_base64url_segment(header_segment, "header")
 
         try:
             header: dict[str, Any] = json.loads(header_data)
@@ -353,15 +370,9 @@ class PyJWS:
                 raise DecodeError("Payload segment must be empty when 'b64' is false.")
             payload = b""
         else:
-            try:
-                payload = base64url_decode(payload_segment)
-            except (TypeError, binascii.Error) as err:
-                raise DecodeError("Invalid payload padding") from err
+            payload = self._decode_base64url_segment(payload_segment, "payload")
 
-        try:
-            signature = base64url_decode(crypto_segment)
-        except (TypeError, binascii.Error) as err:
-            raise DecodeError("Invalid crypto padding") from err
+        signature = self._decode_base64url_segment(crypto_segment, "crypto")
 
         return (payload, signing_input, header, signature)
 
diff --git a/jwt/jwks_client.py b/jwt/jwks_client.py
index 41f333a..cfc9003 100644
--- a/jwt/jwks_client.py
+++ b/jwt/jwks_client.py
@@ -14,6 +14,19 @@ from .exceptions import PyJWKClientConnectionError, PyJWKClientError
 from .jwk_set_cache import JWKSetCache
 
 
+class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
+    def redirect_request(
+        self,
+        req: urllib.request.Request,
+        fp: Any,
+        code: int,
+        msg: str,
+        headers: Any,
+        newurl: str,
+    ) -> None:
+        return None
+
+
 class PyJWKClient:
     def __init__(
         self,
@@ -115,9 +128,11 @@ class PyJWKClient:
         """
         try:
             r = urllib.request.Request(url=self.uri, headers=self.headers)
-            with urllib.request.urlopen(
-                r, timeout=self.timeout, context=self.ssl_context
-            ) as response:
+            handlers: list[Any] = [_NoRedirectHandler()]
+            if self.ssl_context is not None:
+                handlers.append(urllib.request.HTTPSHandler(context=self.ssl_context))
+            opener = urllib.request.build_opener(*handlers)
+            with opener.open(r, timeout=self.timeout) as response:
                 jwk_set = json.load(response)
         except (URLError, TimeoutError) as e:
             if isinstance(e, HTTPError):
diff --git a/jwt/utils.py b/jwt/utils.py
index 56e89bb..914cb50 100644
--- a/jwt/utils.py
+++ b/jwt/utils.py
@@ -113,18 +113,22 @@ _PEMS = {
     b"X509 CRL",
 }
 
-_PEM_RE = re.compile(
-    b"----[- ]BEGIN ("
-    + b"|".join(_PEMS)
-    + b""")[- ]----\r?
-.+?\r?
-----[- ]END \\1[- ]----\r?\n?""",
-    re.DOTALL,
+# Accept PEM formatting variants that the cryptography loader accepts, while
+# retaining the explicit asymmetric-key marker check.
+_PEM_MARKER_RE = re.compile(
+    b"(?=(----[- ](BEGIN|END) (" + b"|".join(_PEMS) + b")[- ]----))"
 )
 
 
 def is_pem_format(key: bytes) -> bool:
-    return bool(_PEM_RE.search(key))
+    begin_markers: dict[bytes, int] = {}
+    for marker in _PEM_MARKER_RE.finditer(key):
+        marker_type, label = marker.group(2), marker.group(3)
+        if marker_type == b"BEGIN":
+            begin_markers[label] = marker.start(1) + len(marker.group(1))
+        elif label in begin_markers and begin_markers[label] < marker.start(1):
+            return True
+    return False
 
 
 # Based on https://github.com/pyca/cryptography/blob/bcb70852d577b3f490f015378c75cba74986297b/src/cryptography/hazmat/primitives/serialization/ssh.py#L40-L46
CYBERSWEEP_FULL_FIX_EOF
