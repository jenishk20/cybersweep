#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /authlib
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/authlib/jose/rfc7518/oct_key.py b/authlib/jose/rfc7518/oct_key.py
index 6888c490..b83def9b 100644
--- a/authlib/jose/rfc7518/oct_key.py
+++ b/authlib/jose/rfc7518/oct_key.py
@@ -41,6 +41,7 @@ class OctKey(Key):
         self.check_key_op(operation)
         if not self.raw_key:
             self.load_raw_key()
+        self._check_key(self.raw_key)
         return self.raw_key
 
     def load_raw_key(self):
@@ -62,6 +63,12 @@ class OctKey(Key):
     def validate_raw_key(cls, key):
         return isinstance(key, bytes)
 
+    @staticmethod
+    def _check_key(raw_key):
+        # PEM parsers accept leading text, including comments and whitespace.
+        if any(marker in raw_key for marker in POSSIBLE_UNSAFE_KEYS):
+            raise ValueError("This key may not be safe to import")
+
     @classmethod
     def import_key(cls, raw, options=None):
         """Import a key from bytes, string, or dict data."""
@@ -77,9 +84,7 @@ class OctKey(Key):
         else:
             raw_key = to_bytes(raw)
 
-            # security check
-            if raw_key.startswith(POSSIBLE_UNSAFE_KEYS):
-                raise ValueError("This key may not be safe to import")
+            cls._check_key(raw_key)
 
             key = cls(raw_key=raw_key, options=options)
         return key
diff --git a/authlib/integrations/base_client/async_openid.py b/authlib/integrations/base_client/async_openid.py
index cf1b0733..d6684587 100644
--- a/authlib/integrations/base_client/async_openid.py
+++ b/authlib/integrations/base_client/async_openid.py
@@ -83,9 +83,6 @@ class AsyncOpenIDMixin:
             )
 
         claims = claims_cls(token.claims, token.header, claims_options, claims_params)
-        # https://github.com/authlib/authlib/issues/259
-        if claims.get("nonce_supported") is False:
-            claims.params["nonce"] = None
         claims.validate(leeway=leeway)
         return UserInfo(claims)
 
diff --git a/authlib/integrations/base_client/sync_openid.py b/authlib/integrations/base_client/sync_openid.py
index 675e0d6c..60535a0c 100644
--- a/authlib/integrations/base_client/sync_openid.py
+++ b/authlib/integrations/base_client/sync_openid.py
@@ -40,7 +40,11 @@ class OpenIDMixin:
     def parse_id_token(
         self, token, nonce, claims_options=None, claims_cls=None, leeway=120
     ):
-        """Return an instance of UserInfo from token's ``id_token``."""
+        """Return UserInfo after validating the token's ``id_token``.
+
+        The expected ``nonce`` is controlled by the application. Token claims
+        such as ``nonce_supported`` cannot disable its validation.
+        """
         if "id_token" not in token:
             return None
 
@@ -78,10 +82,6 @@ class OpenIDMixin:
             )
 
         claims = claims_cls(token.claims, token.header, claims_options, claims_params)
-        # https://github.com/authlib/authlib/issues/259
-        if claims.get("nonce_supported") is False:
-            claims.params["nonce"] = None
-
         claims.validate(leeway=leeway)
         return UserInfo(claims)
 
diff --git a/authlib/oauth2/rfc7523/jwt_bearer.py b/authlib/oauth2/rfc7523/jwt_bearer.py
index 533a6fd9..8336bc3c 100644
--- a/authlib/oauth2/rfc7523/jwt_bearer.py
+++ b/authlib/oauth2/rfc7523/jwt_bearer.py
@@ -55,14 +55,11 @@ class JWTBearerGrant(BaseGrant, TokenEndpointMixin):
     def verify_claims(self, claims: jwt.Claims):
         options = dict(self.CLAIMS_OPTIONS)
         audiences = self.get_audiences()
-        if audiences:
-            options["aud"] = {"essential": True, "values": audiences}
-        else:
-            deprecate(
-                "'get_audiences' must return a non-empty list. "
-                "Audience validation will become mandatory.",
-                version="1.8",
+        if not audiences:
+            raise InvalidGrantError(
+                description="No audience identifiers configured for this authorization server."
             )
+        options["aud"] = {"essential": True, "values": audiences}
 
         claims_requests = jwt.JWTClaimsRegistry(leeway=self.LEEWAY, **options)
         try:
@@ -256,15 +253,15 @@ class JWTBearerGrant(BaseGrant, TokenEndpointMixin):
             The authorization server MUST reject any JWT that does not
             contain its own identity as the intended audience.
 
-        Developers SHOULD implement this method to return the list of valid
+        Developers MUST implement this method to return a non-empty list of valid
         audience values, typically including the token endpoint URL and/or
         the issuer identifier. For example::
 
             def get_audiences(self):
                 return ["https://example.com/oauth/token", "https://example.com"]
 
-        If this method returns an empty list, audience value validation is
-        skipped (only presence is checked).
+        If this method returns an empty list, the assertion is rejected with
+        an ``invalid_grant`` error.
 
         :return: list of valid audience strings
         """
diff --git a/authlib/oidc/core/grants/hybrid.py b/authlib/oidc/core/grants/hybrid.py
index c3605eb8..a423a60b 100644
--- a/authlib/oidc/core/grants/hybrid.py
+++ b/authlib/oidc/core/grants/hybrid.py
@@ -40,7 +40,7 @@ class OpenIDHybridGrant(OpenIDImplicitGrant):
                     code=code,
                     client_id=client.client_id,
                     redirect_uri=request.payload.redirect_uri,
-                    scope=request.payload.scope,
+                    scope=request.scope,
                     nonce=request.payload.data.get("nonce"),
                     user_id=request.user.id,
                 )
@@ -56,7 +56,7 @@ class OpenIDHybridGrant(OpenIDImplicitGrant):
             ),
         )
         redirect_uri = validate_code_authorization_request(self)
-        if not is_openid_scope(self.request.payload.scope):
+        if not is_openid_scope(self.request.scope):
             raise InvalidScopeError(
                 "Missing 'openid' scope",
                 redirect_uri=redirect_uri,
@@ -73,7 +73,7 @@ class OpenIDHybridGrant(OpenIDImplicitGrant):
         token = self.generate_token(
             grant_type="implicit",
             user=grant_user,
-            scope=self.request.payload.scope,
+            scope=self.request.scope,
             include_refresh_token=False,
         )
 
diff --git a/authlib/oidc/core/grants/implicit.py b/authlib/oidc/core/grants/implicit.py
index 360bd8f4..a71d8890 100644
--- a/authlib/oidc/core/grants/implicit.py
+++ b/authlib/oidc/core/grants/implicit.py
@@ -69,7 +69,7 @@ class OpenIDImplicitGrant(LegacyMixin, ImplicitGrant):
 
     def validate_authorization_request(self):
         redirect_uri = super().validate_authorization_request()
-        if not is_openid_scope(self.request.payload.scope):
+        if not is_openid_scope(self.request.scope):
             raise InvalidScopeError(
                 "Missing 'openid' scope",
                 redirect_uri=redirect_uri,
@@ -114,7 +114,7 @@ class OpenIDImplicitGrant(LegacyMixin, ImplicitGrant):
         client = self.request.client
         token = self.generate_token(
             user=grant_user,
-            scope=self.request.payload.scope,
+            scope=self.request.scope,
             include_refresh_token=False,
         )
         if self.request.payload.response_type == "id_token":
CYBERSWEEP_FULL_FIX_EOF
