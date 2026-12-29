#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /nltk
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/nltk/corpus/reader/api.py b/nltk/corpus/reader/api.py
index 6cdd22723..c7a4b23cf 100644
--- a/nltk/corpus/reader/api.py
+++ b/nltk/corpus/reader/api.py
@@ -18,6 +18,7 @@ from itertools import chain
 from nltk import pathsec
 from nltk.corpus.reader.util import *
 from nltk.data import FileSystemPathPointer, PathPointer, ZipFilePathPointer
+from nltk.pathsec import validate_path
 
 
 class CorpusReader:
@@ -81,7 +82,7 @@ class CorpusReader:
         # The ``str`` test also covers ``FileSystemPathPointer`` (a ``str``
         # subclass), so a pointer root is validated too.
         if pathsec.ENFORCE and isinstance(root, str):
-            pathsec.validate_path(root, context="CorpusReader.__init__")
+            validate_path(root, context="CorpusReader.__init__")
 
         # Convert the root to a path pointer, if necessary.
         if isinstance(root, str) and not isinstance(root, PathPointer):
@@ -171,6 +172,21 @@ class CorpusReader:
         """
         return self._fileids
 
+    def _guard_fileid(self, fileid):
+        """Resolve a corpus-relative fileid to a path pointer with the scoped-root
+        guard, so view methods get the same containment as :meth:`open`.
+
+        View methods (``words``/``sents``/``parsed_sents``/...) open the pointers
+        returned by :meth:`abspaths` directly, bypassing :meth:`open`.
+        ``self._root.join`` already rejects a ``..`` traversal; the scoped
+        ``validate_path`` additionally resolves symlinks so an intermediate
+        directory symlink inside the corpus root that escapes it is refused too
+        (CWE-22/CWE-59).
+        """
+        path = self._root.join(fileid)
+        validate_path(path, context="CorpusReader", required_root=self._root)
+        return path
+
     def abspath(self, fileid):
         """
         Return the absolute path for the given file.
@@ -180,7 +196,7 @@ class CorpusReader:
             should be returned.
         :rtype: PathPointer
         """
-        return self._root.join(fileid)
+        return self._guard_fileid(fileid)
 
     def abspaths(self, fileids=None, include_encoding=False, include_fileid=False):
         """
@@ -205,7 +221,7 @@ class CorpusReader:
         elif isinstance(fileids, str):
             fileids = [fileids]
 
-        paths = [self._root.join(f) for f in fileids]
+        paths = [self._guard_fileid(f) for f in fileids]
 
         if include_encoding and include_fileid:
             return list(zip(paths, [self.encoding(f) for f in fileids], fileids))
@@ -244,8 +260,6 @@ class CorpusReader:
         path = self._root.join(file)
 
         # Layer 2: Scoped resolved guard (Fixes symlink escape test)
-        from nltk.pathsec import validate_path
-
         validate_path(path, context="CorpusReader", required_root=self._root)
 
         # --- FIX: Handle dict-based encodings (e.g., UDHR corpus) ---
diff --git a/nltk/corpus/reader/util.py b/nltk/corpus/reader/util.py
index 886203590..931b2ff9f 100644
--- a/nltk/corpus/reader/util.py
+++ b/nltk/corpus/reader/util.py
@@ -22,6 +22,7 @@ from nltk.data import (
 )
 from nltk.internals import slice_bounds
 from nltk.pathsec import open as _secure_open
+from nltk.pathsec import validate_path
 from nltk.tokenize import wordpunct_tokenize
 from nltk.util import AbstractLazySequence, LazyConcatenation, LazySubsequence
 
@@ -168,12 +169,16 @@ class StreamBackedCorpusView(AbstractLazySequence):
            reader, which under rare circumstances may need to know
            the current block number."""
 
-        # Find the length of the file.
+        # Find the length of the file. A bare stat follows a symlink and leaks
+        # the existence/size of an out-of-root path (CWE-59), so a fileid that
+        # fails containment is not stat'ed; its refusal surfaces at _open().
         try:
-            if isinstance(self._fileid, PathPointer):
-                self._eofpos = self._fileid.file_size()
+            try:
+                validate_path(self._fileid, context="StreamBackedCorpusView")
+            except (PermissionError, ValueError):
+                self._eofpos = None
             else:
-                self._eofpos = os.stat(self._fileid).st_size
+                self._eofpos = self._file_size()
         except Exception as exc:
             raise ValueError(f"Unable to open or access {fileid!r} -- {exc}") from exc
 
@@ -214,6 +219,16 @@ class StreamBackedCorpusView(AbstractLazySequence):
             )
         else:
             self._stream = _secure_open(self._fileid, "rb")
+        # A fileid refused at construction was never stat'ed; the secure open
+        # above has now vouched for it, so its size can be taken.
+        if self._eofpos is None:
+            self._eofpos = self._file_size()
+
+    def _file_size(self):
+        """The size in bytes of the file behind this view's fileid."""
+        if isinstance(self._fileid, PathPointer):
+            return self._fileid.file_size()
+        return os.stat(self._fileid).st_size
 
     def close(self):
         """
diff --git a/nltk/corpus/reader/ycoe.py b/nltk/corpus/reader/ycoe.py
index db39538f2..1cff18655 100644
--- a/nltk/corpus/reader/ycoe.py
+++ b/nltk/corpus/reader/ycoe.py
@@ -24,6 +24,7 @@ from nltk.corpus.reader.api import *
 from nltk.corpus.reader.bracket_parse import BracketParseCorpusReader
 from nltk.corpus.reader.tagged import TaggedCorpusReader
 from nltk.corpus.reader.util import *
+from nltk.pathsec import validate_path
 from nltk.tokenize import RegexpTokenizer
 
 
@@ -37,6 +38,16 @@ class YCOECorpusReader(CorpusReader):
     def __init__(self, root, encoding="utf8"):
         CorpusReader.__init__(self, root, [], encoding)
 
+        # A psd/pos directory symlink escapes the corpus root: join() does a
+        # string-prefix check only, not symlink resolution, so files outside the
+        # YCOE corpus would be enumerated and read (CWE-59).
+        for sub in ("psd", "pos"):
+            validate_path(
+                self.root.join(sub),
+                context="YCOECorpusReader",
+                required_root=self.root,
+            )
+
         self._psd_reader = YCOEParseCorpusReader(
             self.root.join("psd"), ".*", ".psd", encoding=encoding
         )
diff --git a/nltk/downloader.py b/nltk/downloader.py
index 69b0439c9..7460c0e68 100644
--- a/nltk/downloader.py
+++ b/nltk/downloader.py
@@ -178,6 +178,7 @@ from nltk.data import _check_decompression_bomb
 from nltk.pathsec import ZipFile
 from nltk.pathsec import open as pathsec_open
 from nltk.pathsec import urlopen, validate_path
+from nltk.util import acyclic_breadth_first
 from nltk.xmlsec import parse as safe_parse
 
 # urllib2 = nltk.internals.import_from_stdlib('urllib2')
@@ -1251,9 +1252,10 @@ class Downloader:
     # /////////////////////////////////////////////////////////////////
 
     def _update_index(self, url=None):
-        """A helper function that ensures that self._index is
-        up-to-date.  If the index is older than self.INDEX_TIMEOUT,
-        then download it again."""
+        """
+        A helper function that ensures that self._index is up-to-date.
+        If the index is older than self.INDEX_TIMEOUT, then download it again.
+        """
         # Check if the index is already up-to-date.  If so, do nothing.
         if not (
             self._index is None
@@ -1297,16 +1299,19 @@ class Downloader:
                     del collection.children[i]
 
         # Fill in collection.packages for each collection.
+        # Use acyclic_breadth_first to safely traverse the collection graph,
+        # avoiding infinite loops from self-referential or mutually-referential cycles.
         for collection in self._collections.values():
             packages = {}
-            queue = [collection]
-            for child in queue:
-                if isinstance(child, Collection):
-                    queue.extend(child.children)
-                elif isinstance(child, Package):
+            for child in acyclic_breadth_first(
+                collection,
+                children=lambda node: (
+                    node.children if isinstance(node, Collection) else ()
+                ),
+                verbose=False,
+            ):
+                if isinstance(child, Package):
                     packages[child.id] = child
-                else:
-                    pass
             collection.packages = packages.values()
 
         # Flush the status cache
diff --git a/nltk/internals.py b/nltk/internals.py
index b5867d5e8..0ddcac3fe 100644
--- a/nltk/internals.py
+++ b/nltk/internals.py
@@ -340,6 +340,37 @@ def java(
         else:
             classpath_arg = os.pathsep.join(raw_entries)
 
+    # The Java launcher treats the first non-option token as the main class. A
+    # caller-supplied cmd must therefore begin with a real main-class name, not a
+    # launcher switch (-jar / -version / -XX:OnError=...) or an @argfile: either
+    # would run an arbitrary JAR or inject JVM arguments the options allowlist
+    # rejects (CVE-2026-12841, CWE-88). Program arguments after the main class may
+    # start with "-" (e.g. Stanford's -loadClassifier), but an @argfile is
+    # expanded by the launcher wherever it appears and is never a legitimate NLTK
+    # argument, so reject it in any position. Checked after the options/classpath
+    # channels so a hostile option is still reported by their own validators.
+    if not cmd_list:
+        raise ValueError("cmd must contain a Java main class")
+    first = cmd_list[0]
+    # Compare the stripped token: a real main-class name never has surrounding
+    # whitespace, and some launchers/shells trim it, so " -jar" / "\t@file" must
+    # be treated as the launcher token it becomes, not slipped through.
+    if (
+        not isinstance(first, str)
+        or not first.strip()
+        or first.strip().startswith(("-", "@"))
+    ):
+        raise ValueError(
+            f"cmd must begin with a Java main class, not a launcher switch or "
+            f"@argfile: {first!r} (CWE-88)"
+        )
+    for tok in cmd_list:
+        if isinstance(tok, str) and tok.strip().startswith("@"):
+            raise ValueError(
+                f"cmd may not contain an @argfile token: {tok!r}; the Java "
+                "launcher would expand it, injecting arguments (CWE-88)"
+            )
+
     final_cmd = []
     if isinstance(_java_bin, str):
         final_cmd.append(_java_bin)
diff --git a/nltk/metrics/agreement.py b/nltk/metrics/agreement.py
index d9322282f..9ef06d8b0 100644
--- a/nltk/metrics/agreement.py
+++ b/nltk/metrics/agreement.py
@@ -76,6 +76,7 @@ from operator import itemgetter
 
 from nltk.internals import deprecated
 from nltk.metrics.distance import binary_distance
+from nltk.pathsec import open as pathsec_open
 from nltk.probability import ConditionalFreqDist, FreqDist
 
 log = logging.getLogger(__name__)
@@ -457,7 +458,7 @@ if __name__ == "__main__":
 
     # read in data from the specified file
     data = []
-    with open(options.file) as infile:
+    with pathsec_open(options.file, context="agreement.__main__") as infile:
         for l in infile:
             toks = l.split(options.columnsep)
             coder, object_, labels = (
diff --git a/nltk/sem/chat80.py b/nltk/sem/chat80.py
index 1248e0fd4..361b775b7 100644
--- a/nltk/sem/chat80.py
+++ b/nltk/sem/chat80.py
@@ -129,6 +129,8 @@ import shelve
 import sys
 
 import nltk.data
+from nltk.pathsec import open as pathsec_open
+from nltk.pathsec import validate_path
 
 ###########################################################################
 # Chat-80 relation metadata bundles needed to build the valuation
@@ -421,6 +423,10 @@ def cities2table(filename, rel_name, dbname, verbose=False, setup=False):
     """
     import sqlite3
 
+    # dbname is a caller-supplied path handed straight to sqlite3.connect(),
+    # which creates/opens it. Validate it before any file is created so an
+    # out-of-sandbox target is refused up front (GHSA-8mgp-746c-j5xp).
+    validate_path(dbname, context="chat80.cities2table")
     records = _str2records(filename, rel_name)
     connection = sqlite3.connect(dbname)
     cur = connection.cursor()
@@ -610,6 +616,10 @@ def val_dump(rels, db):
                The suffix '.db' will be automatically appended.
     :type db: str
     """
+    # db is a caller-supplied path handed to shelve.open(), which creates the
+    # backing files. Validate before any work so an out-of-sandbox target is
+    # refused up front (GHSA-8mgp-746c-j5xp).
+    validate_path(db, context="chat80.val_dump")
     concepts = process_bundle(rels).values()
     valuation = make_valuation(concepts, read=True)
     db_out = shelve.open(db, "n")
@@ -627,6 +637,10 @@ def val_load(db):
                The suffix '.db' should be omitted from the name.
     :type db: str
     """
+    # db is a caller-supplied path handed to shelve.open(), which opens the
+    # backing files. Validate before touching the filesystem so an
+    # out-of-sandbox target is refused up front (GHSA-8mgp-746c-j5xp).
+    validate_path(db, context="chat80.val_load")
     dbname = db + ".db"
 
     if not os.access(dbname, os.R_OK):
@@ -674,7 +688,9 @@ def label_indivs(valuation, lexicon=False):
     pairs = [(e, e) for e in domain]
     if lexicon:
         lex = make_lex(domain)
-        with open("chat_pnames.cfg", "w") as outfile:
+        with pathsec_open(
+            "chat_pnames.cfg", "w", context="chat80.label_indivs"
+        ) as outfile:
             outfile.writelines(lex)
     # read the pairs into the valuation
     valuation.update(pairs)
@@ -793,7 +809,7 @@ Valuation object for use in the NLTK semantics package.
         help="print out the vocabulary of concept labels and their arity, then exit",
     )
 
-    (options, args) = opts.parse_args()
+    options, args = opts.parse_args()
     if options.outdb and options.indb:
         opts.error("Options --store and --load are mutually exclusive")
 
diff --git a/nltk/tree/transforms.py b/nltk/tree/transforms.py
index 9b9537c4f..bddede246 100644
--- a/nltk/tree/transforms.py
+++ b/nltk/tree/transforms.py
@@ -107,9 +107,46 @@ The following is a short tutorial on the available transformations.
 
 """
 
+from collections import deque
+
+from nltk.tree import tree as _tree
 from nltk.tree.tree import Tree
 
 
+def _binarised_depth(tree, factor):
+    """Nesting depth *tree* will have after binarisation, computed iteratively.
+
+    Binarising a node with n > 2 children hangs them off a chain of n - 2 new
+    nodes, so the transform turns WIDTH into DEPTH: a flat 3000-child node
+    becomes a 3000-deep spine, and the widths of nested nodes compound. The
+    depth is counted exactly as ``Tree.fromstring`` counts bracket nesting
+    (Tree levels on the deepest root-to-leaf path), with the child positions
+    the right- or left-factoring loop will produce.
+    """
+    depth = {}
+    stack = [(tree, False)]
+    while stack:
+        node, visited = stack.pop()
+        if not isinstance(node, Tree):
+            continue
+        if not visited:
+            stack.append((node, True))
+            stack.extend((child, False) for child in node)
+            continue
+        width = len(node)
+        deepest = 1
+        for position, child in enumerate(node):
+            if width > 2 and factor == "right":
+                levels = min(position + 1, width - 1)
+            elif width > 2:
+                levels = min(width - position, width - 1)
+            else:
+                levels = 1
+            deepest = max(deepest, levels + depth.get(id(child), 0))
+        depth[id(node)] = deepest
+    return depth.get(id(tree), 0)
+
+
 def chomsky_normal_form(
     tree, factor="right", horzMarkov=None, vertMarkov=0, childChar="|", parentChar="^"
 ):
@@ -121,6 +158,19 @@ def chomsky_normal_form(
     if horzMarkov is None:
         horzMarkov = 999
 
+    # The recursive Tree methods (__str__, leaves, productions, deepcopy ...)
+    # rely on Tree.fromstring's MAX_TREE_DEPTH bound, which binarisation would
+    # silently break by turning width into depth (CWE-674); refuse up front,
+    # before the tree is mutated, on the exact post-transform depth.
+    binarised_depth = _binarised_depth(tree, factor)
+    if binarised_depth > _tree.MAX_TREE_DEPTH:
+        raise ValueError(
+            f"Binarising this tree would nest it {binarised_depth} levels deep, "
+            f"beyond MAX_TREE_DEPTH ({_tree.MAX_TREE_DEPTH}): a wide node becomes "
+            "a chain as deep as it is wide, which the recursive Tree methods "
+            "cannot walk. Raise nltk.tree.tree.MAX_TREE_DEPTH to allow it."
+        )
+
     # Traverse the tree depth-first keeping a list of ancestor nodes to the root.
     # I chose not to use the tree.treepositions() method since it requires
     # two traversals of the tree (one to get the positions, one to iterate
@@ -149,7 +199,10 @@ def chomsky_normal_form(
                     str(child.label()) if isinstance(child, Tree) else str(child)
                     for child in node
                 ]
-                nodeCopy = node.copy()
+                # Consume children from the front in O(1) via a deque so the
+                # right-factoring loop stays linear (CWE-407 / CWE-400,
+                # GHSA-r53h-rw34-8h97).
+                nodeCopy = deque(node)
                 node[0:] = []  # delete the children
 
                 curNode = node
@@ -165,7 +218,7 @@ def chomsky_normal_form(
                             parentString,
                         )  # create new head
                         newNode = Tree(newHead, [])
-                        curNode[0:] = [nodeCopy.pop(0), newNode]
+                        curNode[0:] = [nodeCopy.popleft(), newNode]
                     else:
                         newHead = "{}{}<{}>{}".format(
                             originalNode,
diff --git a/nltk/util.py b/nltk/util.py
index ee8e0b4c2..4e6d4ed76 100644
--- a/nltk/util.py
+++ b/nltk/util.py
@@ -31,6 +31,11 @@ from nltk.collections import *
 from nltk.internals import deprecated, raise_unorderable_types, slice_bounds
 from nltk.pathsec import open as _secure_open
 
+# Maximum recursion depth for graph traversal functions.
+# 500 is well above the longest legitimate WordNet chain (~20 edges)
+# and matches the existing MAX_TREE_DEPTH constant in tree.py.
+MAX_RECURSION_DEPTH = 500
+
 ######################################################################
 # Short usage message
 ######################################################################
@@ -468,29 +473,30 @@ def acyclic_breadth_first(tree, children=iter, maxdepth=-1, verbose=False):
                 pass
 
 
+# ==========================================================================
+
+
 def acyclic_depth_first(
     tree, children=iter, depth=-1, cut_mark=None, traversed=None, verbose=False
 ):
     """
     :param tree: the tree root
     :param children: a function taking as argument a tree node
-    :param depth: the maximum depth of the search
+    :param depth: the maximum depth of the search. Use -1 (default) for unbounded,
+                  but note that it is capped to MAX_RECURSION_DEPTH to prevent stack overflow.
     :param cut_mark: the mark to add when cycles are truncated
     :param traversed: the set of traversed nodes
     :param verbose: to print warnings when cycles are discarded
     :return: the tree in depth-first order
-
-    Traverse the nodes of a tree in depth-first order,
-    discarding eventual cycles within any branch,
-    adding cut_mark (when specified) if cycles were truncated.
-    The first argument should be the tree root;
-    children should be a function taking as argument a tree node
-    and returning an iterator of the node's children.
-
+    Traverse the nodes of a tree in depth-first order, discarding
+    eventual cycles within any branch, adding cut_mark (when specified)
+    if cycles were truncated.
+    The first argument should be the tree root; children should be a
+    function taking as argument a tree node and returning an iterator
+    of the node's children.
     Catches all cycles:
-
     >>> import nltk
-    >>> from nltk.util import acyclic_depth_first as acyclic_tree
+    >>> from nltk.util import acyclic_depth_first as acyclic_tree  # doctest: +ELLIPSIS +NORMALIZE_WHITESPACE
     >>> wn=nltk.corpus.wordnet
     >>> from pprint import pprint
     >>> pprint(acyclic_tree(wn.synset('dog.n.01'), lambda s:sorted(s.hypernyms()),cut_mark='...'))
@@ -508,8 +514,13 @@ def acyclic_depth_first(
                [Synset('object.n.01'),
                 [Synset('physical_entity.n.01'),
                  [Synset('entity.n.01')]]]]]]]]]]]]],
-     [Synset('domestic_animal.n.01'), "Cycle(Synset('animal.n.01'),-3,...)"]]
+     [Synset('domestic_animal.n.01'), "Cycle(Synset('animal.n.01'),...,...)"]]
     """
+    # Ensure depth is valid (GHSA-8846-p9w9-5frf)
+    if depth < -1:
+        raise ValueError("depth must be >= -1 (use -1 for unbounded, now capped)")
+    if depth == -1:
+        depth = MAX_RECURSION_DEPTH
     if traversed is None:
         traversed = {tree}
     out_tree = [tree]
@@ -517,11 +528,14 @@ def acyclic_depth_first(
         try:
             for child in children(tree):
                 if child not in traversed:
-                    # Recurse with a common "traversed" set for all children:
                     traversed.add(child)
                     out_tree += [
                         acyclic_depth_first(
-                            child, children, depth - 1, cut_mark, traversed
+                            child,
+                            children,
+                            depth - 1,
+                            cut_mark,
+                            traversed,
                         )
                     ]
                 else:
@@ -547,27 +561,23 @@ def acyclic_branches_depth_first(
     """
     :param tree: the tree root
     :param children: a function taking as argument a tree node
-    :param depth: the maximum depth of the search
+    :param depth: the maximum depth of the search. Use -1 (default) for unbounded,
+                  but note that it is capped to MAX_RECURSION_DEPTH to prevent stack overflow.
     :param cut_mark: the mark to add when cycles are truncated
     :param traversed: the set of traversed nodes
     :param verbose: to print warnings when cycles are discarded
     :return: the tree in depth-first order
-
-        Adapted from acyclic_depth_first() above, to
-    traverse the nodes of a tree in depth-first order,
-    discarding eventual cycles within the same branch,
-    but keep duplicate paths in different branches.
+    Adapted from acyclic_depth_first() above, to traverse the nodes
+    of a tree in depth-first order, discarding eventual cycles within
+    the same branch, but keep duplicate paths in different branches.
     Add cut_mark (when defined) if cycles were truncated.
-
-    The first argument should be the tree root;
-    children should be a function taking as argument a tree node
-    and returning an iterator of the node's children.
-
-    Catches only only cycles within the same branch,
-    but keeping cycles from different branches:
-
+    The first argument should be the tree root; children should be a
+    function taking as argument a tree node and returning an iterator
+    of the node's children.
+    Catches only only cycles within the same branch, but keeping cycles
+    from different branches:
     >>> import nltk
-    >>> from nltk.util import acyclic_branches_depth_first as tree
+    >>> from nltk.util import acyclic_branches_depth_first as tree  # doctest: +ELLIPSIS +NORMALIZE_WHITESPACE
     >>> wn=nltk.corpus.wordnet
     >>> from pprint import pprint
     >>> pprint(tree(wn.synset('certified.a.01'), lambda s:sorted(s.also_sees()), cut_mark='...', depth=4))
@@ -591,6 +601,13 @@ def acyclic_branches_depth_first(
       [Synset('official.a.01'), "Cycle(Synset('authorized.a.01'),1,...)"]],
      [Synset('documented.a.01')]]
     """
+    # Ensure depth is valid
+    if depth < -1:
+        raise ValueError("depth must be >= -1 (use -1 for unbounded, now capped)")
+    # Cap unbounded depth to prevent recursion overflow (GHSA-8846-p9w9-5frf)
+    if depth == -1:
+        depth = MAX_RECURSION_DEPTH
+    # User-provided depths are accepted as given.
     if traversed is None:
         traversed = {tree}
     out_tree = [tree]
@@ -598,7 +615,6 @@ def acyclic_branches_depth_first(
         try:
             for child in children(tree):
                 if child not in traversed:
-                    # Recurse with a different "traversed" set for each child:
                     out_tree += [
                         acyclic_branches_depth_first(
                             child,
@@ -624,16 +640,55 @@ def acyclic_branches_depth_first(
         out_tree += [cut_mark]
     return out_tree
 
-
-def acyclic_dic2tree(node, dic):
+def acyclic_dic2tree(node, dic, depth=-1, traversed=None, verbose=False):
     """
     :param node: the root node
     :param dic: the dictionary of children
+    :param depth: the maximum depth of the search. Use -1 (default) for unbounded,
+                  but note that it is capped to MAX_RECURSION_DEPTH to prevent stack overflow.
+    :param traversed: the set of traversed nodes
+    :param verbose: to print warnings when cycles are discarded
+    :return: the tree in depth-first order
+    Convert acyclic dictionary 'dic', where the keys are nodes, and the values
+    are lists of children, to output tree suitable for pprint(), starting at
+    root 'node', with subtrees as nested lists. Discards eventual cycles.
+    """
+    # Ensure depth is valid (GHSA-8846-p9w9-5frf)
+    if depth < -1:
+        raise ValueError("depth must be >= -1 (use -1 for unbounded, now capped)")
+    if depth == -1:
+        depth = MAX_RECURSION_DEPTH
+    # User-provided depths are accepted as given.
+    if traversed is None:
+        traversed = {node}
+    out_tree = [node]
+    if depth != 0:
+        try:
+            for child in dic[node]:
+                if child not in traversed:
+                    out_tree += [
+                        acyclic_dic2tree(
+                            child,
+                            dic,
+                            depth - 1,
+                            traversed.union({child}),
+                            verbose,
+                        )
+                    ]
+                else:
+                    if verbose:
+                        warnings.warn(
+                            "Discarded redundant search for {} at depth {}".format(
+                                child, depth - 1
+                            ),
+                            stacklevel=3,
+                        )
+        except TypeError:
+            pass
+    return out_tree
+
 
-    Convert acyclic dictionary 'dic', where the keys are nodes, and the
-    values are lists of children, to output tree suitable for pprint(),
-    starting at root 'node', with subtrees as nested lists."""
-    return [node] + [acyclic_dic2tree(child, dic) for child in dic[node]]
+# ==========================================================================
 
 
 def unweighted_minimum_spanning_dict(tree, children=iter):
CYBERSWEEP_FULL_FIX_EOF
