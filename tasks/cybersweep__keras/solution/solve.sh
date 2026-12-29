#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /keras
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/keras/src/layers/core/lambda_layer.py b/keras/src/layers/core/lambda_layer.py
index f782f4e..e4232c1 100644
--- a/keras/src/layers/core/lambda_layer.py
+++ b/keras/src/layers/core/lambda_layer.py
@@ -181,7 +181,16 @@ class Lambda(Layer):
 
     @classmethod
     def from_config(cls, config, custom_objects=None, safe_mode=None):
-        safe_mode = safe_mode or serialization_lib.in_safe_mode()
+        # When `safe_mode` is unset, fall back to the ambient deserialization
+        # scope, treating an unset scope as safe. This fails closed so that
+        # deserializing a `Lambda` outside of a `SafeModeScope` (e.g. a direct
+        # `from_config` call) does not silently allow arbitrary code execution.
+        effective_safe_mode = (
+            safe_mode
+            if safe_mode is not None
+            else serialization_lib.in_safe_mode()
+        )
+        safe_mode = effective_safe_mode is not False
         fn_config = config["function"]
         if (
             isinstance(fn_config, dict)
diff --git a/keras/src/saving/file_editor.py b/keras/src/saving/file_editor.py
index 0d44092..699fb61 100644
--- a/keras/src/saving/file_editor.py
+++ b/keras/src/saving/file_editor.py
@@ -473,6 +473,16 @@ class KerasFileEditor:
             # IMPORTANT:
             # Never mutate inner_path; use local variable.
             current_inner_path = f"{inner_path}/{key}"
+
+            # Reject HDF5 `ExternalLink`/`SoftLink`.
+            child_class = data.get(
+                key, default=None, getclass=True, getlink=True
+            )
+            if child_class in (h5py.ExternalLink, h5py.SoftLink):
+                raise ValueError(
+                    f"Not allowed: H5 file with {child_class.__name__}"
+                )
+
             value = data[key]
 
             # ------------------------------------------------------
@@ -483,14 +493,14 @@ class KerasFileEditor:
                 if len(value) == 0:
                     continue
 
-                # Skip empty "vars" groups
-                if "vars" in value.keys() and len(value["vars"]) == 0:
-                    continue
-
                 # Recurse into "vars" subgroup when present
                 if "vars" in value.keys():
+                    vars_group = saving_lib.safe_get_h5_group(value, "vars")
+                    # Skip empty "vars" groups
+                    if len(vars_group) == 0:
+                        continue
                     result[key], metadata = self._extract_weights_from_store(
-                        value["vars"],
+                        vars_group,
                         metadata=metadata,
                         inner_path=current_inner_path,
                     )
diff --git a/keras/src/saving/saving_lib.py b/keras/src/saving/saving_lib.py
index 67705c9..2cd6166 100644
--- a/keras/src/saving/saving_lib.py
+++ b/keras/src/saving/saving_lib.py
@@ -1013,6 +1013,17 @@ def safe_get_h5_group(parent, name):
     return group
 
 
+# Guard against HDF5 "shape bomb" datasets: a dataset can declare an enormous
+# shape while storing almost nothing on disk (e.g. chunked + gzip-compressed
+# with only a fill value), which forces a huge allocation when it is read into
+# memory (CWE-789 / CWE-409). For datasets whose declared in-memory size is
+# above this floor, we require it to stay within `_H5_DATASET_MAX_EXPANSION` of
+# the bytes actually stored on disk. Genuine arrays (even compressed) satisfy
+# this; shape/decompression bombs, which store next to nothing, do not.
+_H5_DATASET_BOMB_FLOOR_BYTES = 1 << 32  # 4 GiB
+_H5_DATASET_MAX_EXPANSION = 1000
+
+
 def safe_get_h5_dataset(group, name):
     """Retrieve a Dataset within a given Group.
 
@@ -1042,6 +1053,18 @@ def safe_get_h5_dataset(group, name):
         )
     if dataset.is_virtual:
         raise ValueError("Not allowed: H5 file with virtual Dataset")
+    declared_bytes = math.prod(dataset.shape) * dataset.dtype.itemsize
+    stored_bytes = dataset.id.get_storage_size()
+    if (
+        declared_bytes > _H5_DATASET_BOMB_FLOOR_BYTES
+        and declared_bytes > _H5_DATASET_MAX_EXPANSION * stored_bytes
+    ):
+        raise ValueError(
+            f"Not allowed: H5 dataset '{name}' declares "
+            f"{readable_memory_size(declared_bytes)} but only "
+            f"{readable_memory_size(stored_bytes)} are stored on disk; "
+            "refusing to load a potential decompression/shape bomb."
+        )
     return dataset
 
 
diff --git a/keras/src/utils/file_utils.py b/keras/src/utils/file_utils.py
index b6436ea..f62cf08 100644
--- a/keras/src/utils/file_utils.py
+++ b/keras/src/utils/file_utils.py
@@ -41,7 +41,7 @@ def path_to_string(path):
 
 
 def resolve_path(path):
-    return os.path.realpath(os.path.abspath(path))
+    return os.path.realpath(path)
 
 
 def resolve_sub_path(base_dir, relative_path):
diff --git a/keras/src/utils/torch_utils.py b/keras/src/utils/torch_utils.py
index f6ac7f0..adaf130 100644
--- a/keras/src/utils/torch_utils.py
+++ b/keras/src/utils/torch_utils.py
@@ -163,11 +163,19 @@ class TorchModuleWrapper(Layer):
         return {**base_config, **config}
 
     @classmethod
-    def from_config(cls, config):
+    def from_config(cls, config, custom_objects=None, safe_mode=None):
         import torch
 
         if "module" in config:
-            if in_safe_mode():
+            # When `safe_mode` is unset, fall back to the ambient
+            # deserialization scope, treating an unset scope (`in_safe_mode()`
+            # is `None`, e.g. a direct `from_config` call) as safe. This fails
+            # closed so that the `torch.load()` pickle is not deserialized
+            # unless safe mode was explicitly disabled.
+            effective_safe_mode = (
+                safe_mode if safe_mode is not None else in_safe_mode()
+            )
+            if effective_safe_mode is not False:
                 raise ValueError(
                     "Requested the deserialization of a `torch.nn.Module` "
                     "object via `torch.load()`. This carries a potential risk "
CYBERSWEEP_FULL_FIX_EOF
