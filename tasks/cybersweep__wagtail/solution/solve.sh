#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /wagtail
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/wagtail/actions/copy_for_translation.py b/wagtail/actions/copy_for_translation.py
index 589ab8d9a4..406975492b 100644
--- a/wagtail/actions/copy_for_translation.py
+++ b/wagtail/actions/copy_for_translation.py
@@ -72,7 +72,10 @@ class CopyPageForTranslationAction:
         if (
             self.user
             and not skip_permission_checks
-            and not self.user.has_perms(["simple_translation.submit_translation"])
+            and not (
+                self.user.has_perms(["simple_translation.submit_translation"])
+                and self.page.permissions_for_user(self.user).can_edit()
+            )
         ):
             raise CopyPageForTranslationPermissionError(
                 "You do not have permission to submit a translation for this page."
diff --git a/wagtail/actions/copy_page.py b/wagtail/actions/copy_page.py
index 2bd9e51164..ec77da8e5d 100644
--- a/wagtail/actions/copy_page.py
+++ b/wagtail/actions/copy_page.py
@@ -100,7 +100,7 @@ class CopyPageAction:
                 )
 
             if self.keep_live:
-                destination_perms = self.to.permissions_for_user(self.user)
+                destination_perms = to.permissions_for_user(self.user)
 
                 if not destination_perms.can_publish_subpage():
                     raise CopyPagePermissionError(
diff --git a/wagtail/actions/create_alias.py b/wagtail/actions/create_alias.py
index c1ff37e83a..c5daff991e 100644
--- a/wagtail/actions/create_alias.py
+++ b/wagtail/actions/create_alias.py
@@ -84,6 +84,15 @@ class CreatePageAliasAction:
                 "You cannot copy a tree branch recursively into itself"
             )
 
+        if (
+            self.user
+            and not skip_permission_checks
+            and not self.page.permissions_for_user(self.user).can_copy_to(parent)
+        ):
+            raise CreatePageAliasPermissionError(
+                "You do not have permission to create an alias of this page."
+            )
+
         if (
             self.user
             and not skip_permission_checks
diff --git a/wagtail/admin/api/views.py b/wagtail/admin/api/views.py
index 6b669f408d..bf6a4e10bc 100644
--- a/wagtail/admin/api/views.py
+++ b/wagtail/admin/api/views.py
@@ -8,6 +8,7 @@ from rest_framework.response import Response
 
 from wagtail.api.v2.views import PagesAPIViewSet
 from wagtail.models import Page
+from wagtail.permission_policies.pages import PagePermissionPolicy
 
 from .actions.convert_alias import ConvertAliasPageAPIAction
 from .actions.copy import CopyPageAPIAction
@@ -95,17 +96,33 @@ class PagesAdminAPIViewSet(PagesAPIViewSet):
         This is used as the base for get_queryset and is also used to find the
         parent pages when using the child_of and descendant_of filters as well.
         """
-        return Page.objects.all()
+        return PagePermissionPolicy().explorable_instances(self.request.user)
 
     def get_queryset(self):
-        queryset = super().get_queryset()
+        # override PagesAPIViewSet.get_queryset to disallow filtering by page type
+        queryset = self.get_base_queryset()
+        queryset = queryset.exclude(depth=1)
 
-        # Hide root page
-        # TODO: Add "include_root" flag
-        queryset = queryset.exclude(depth=1).defer_streamfields().specific()
+        queryset = queryset.defer_streamfields().specific()
 
         return queryset
 
+    def get_serializer_class(self):
+        # override to ignore the fields parameter and hard code to fields=parent
+        if self.action == "listing_view":
+            show_details = False
+            fields_config = [("parent", False, None)]
+        else:
+            show_details = True
+            fields_config = []
+
+        return self._get_serializer_class(
+            self.request.wagtailapi_router,
+            Page,
+            fields_config,
+            show_details=show_details,
+        )
+
     def get_type_info(self):
         types = OrderedDict()
 
diff --git a/wagtail/admin/forms/pages.py b/wagtail/admin/forms/pages.py
index 38eba97ea3..ada79691f7 100644
--- a/wagtail/admin/forms/pages.py
+++ b/wagtail/admin/forms/pages.py
@@ -5,6 +5,7 @@ from django.utils.translation import ngettext
 
 from wagtail.admin import widgets
 from wagtail.models import Page, PageViewRestriction
+from wagtail.permissions import page_permission_policy
 
 from .models import WagtailAdminModelForm
 from .view_restrictions import BaseViewRestrictionForm
@@ -14,8 +15,9 @@ class CopyForm(forms.Form):
     def __init__(self, *args, **kwargs):
         # CopyPage must be passed a 'page' kwarg indicating the page to be copied
         self.page = kwargs.pop("page")
-        self.user = kwargs.pop("user", None)
-        can_publish = kwargs.pop("can_publish")
+        self.user = kwargs.pop("user")
+        can_publish = page_permission_policy.user_has_permission(self.user, "publish")
+
         super().__init__(*args, **kwargs)
         self.fields["new_title"] = forms.CharField(
             initial=self.page.title, label=_("New title")
@@ -92,8 +94,25 @@ class CopyForm(forms.Form):
         # New parent page given in form or parent of source, if parent_page is empty
         parent_page = cleaned_data.get("new_parent_page") or self.page.get_parent()
 
-        # check if user is allowed to create a page at given location.
-        if not parent_page.permissions_for_user(self.user).can_add_subpage():
+        # creating an alias requires publish permission
+        is_publishing = cleaned_data.get("publish_copies") or cleaned_data.get("alias")
+
+        # If the user requested to publish the copies, check they're allowed to publish at the destination
+        if (
+            is_publishing
+            and not parent_page.permissions_for_user(self.user).can_publish_subpage()
+        ):
+            self._errors["new_parent_page"] = self.error_class(
+                [
+                    _('You do not have permission to publish pages at "%(page_title)s"')
+                    % {
+                        "page_title": parent_page.specific_deferred.get_admin_display_title()
+                    }
+                ]
+            )
+
+        # check if user is allowed to copy the pages.
+        if not self.page.permissions_for_user(self.user).can_copy_to(parent_page):
             self._errors["new_parent_page"] = self.error_class(
                 [
                     _('You do not have permission to copy to page "%(page_title)s"')
diff --git a/wagtail/admin/rich_text/converters/editor_html.py b/wagtail/admin/rich_text/converters/editor_html.py
index d7cd0c36b6..7571ddc5f5 100644
--- a/wagtail/admin/rich_text/converters/editor_html.py
+++ b/wagtail/admin/rich_text/converters/editor_html.py
@@ -91,7 +91,7 @@ class DbWhitelister(Whitelister):
             tag.replace_with(embed_tag)
         elif tag.name == "a" and "data-linktype" in tag.attrs:
             # first, whitelist the contents of this tag
-            for child in tag.contents:
+            for child in list(tag.contents):
                 self.clean_node(doc, child)
 
             link_type = tag["data-linktype"]
diff --git a/wagtail/admin/views/collection_privacy.py b/wagtail/admin/views/collection_privacy.py
index 9fe5c3f0f6..39be4a12e4 100644
--- a/wagtail/admin/views/collection_privacy.py
+++ b/wagtail/admin/views/collection_privacy.py
@@ -9,7 +9,9 @@ from wagtail.permissions import collection_permission_policy
 
 def set_privacy(request, collection_id):
     collection = get_object_or_404(Collection, id=collection_id)
-    if not collection_permission_policy.user_has_permission(request.user, "change"):
+    if not collection_permission_policy.user_has_permission_for_instance(
+        request.user, "change", collection
+    ):
         raise PermissionDenied
 
     # fetch restriction records in depth order so that ancestors appear first
diff --git a/wagtail/admin/views/generic/models.py b/wagtail/admin/views/generic/models.py
index efab17d2ed..492e1c9068 100644
--- a/wagtail/admin/views/generic/models.py
+++ b/wagtail/admin/views/generic/models.py
@@ -614,9 +614,17 @@ class CreateView(
 
 class CopyViewMixin:
     def get_object(self, queryset=None):
-        return get_object_or_404(
+        obj = get_object_or_404(
             self.model, pk=unquote(str(self.kwargs[self.pk_url_kwarg]))
         )
+        if (
+            self.permission_policy
+            and not self.permission_policy.user_has_any_permission_for_instance(
+                self.request.user, ["change", "view"], obj
+            )
+        ):
+            raise PermissionDenied
+        return obj
 
     def get_initial_form_instance(self):
         return self.get_object()
diff --git a/wagtail/admin/views/mixins.py b/wagtail/admin/views/mixins.py
index 04350c18d3..156141eba4 100644
--- a/wagtail/admin/views/mixins.py
+++ b/wagtail/admin/views/mixins.py
@@ -212,6 +212,9 @@ class SpreadsheetExportMixin:
             cell = WriteOnlyCell(
                 worksheet, self.preprocess_field_value(field, value, self.FORMAT_XLSX)
             )
+            if cell.data_type == "f":
+                # override anything that openpyxl detects as a formula back to a string
+                cell.data_type = "s"
             if date_format and isinstance(value, datetime.datetime):
                 cell.number_format = date_format
             yield cell
diff --git a/wagtail/admin/views/pages/copy.py b/wagtail/admin/views/pages/copy.py
index 3e98b2cd97..49f4da6c39 100644
--- a/wagtail/admin/views/pages/copy.py
+++ b/wagtail/admin/views/pages/copy.py
@@ -1,4 +1,5 @@
-from django.shortcuts import redirect
+from django.core.exceptions import PermissionDenied
+from django.shortcuts import get_object_or_404, redirect
 from django.template.response import TemplateResponse
 from django.utils.translation import gettext as _
 
@@ -6,26 +7,22 @@ from wagtail import hooks
 from wagtail.actions.copy_page import CopyPageAction
 from wagtail.actions.create_alias import CreatePageAliasAction
 from wagtail.admin import messages
-from wagtail.admin.auth import user_has_any_page_permission, user_passes_test
 from wagtail.admin.forms.pages import CopyForm
 from wagtail.admin.utils import get_valid_next_url_from_request
 from wagtail.models import Page
 
 
-@user_passes_test(user_has_any_page_permission)
 def copy(request, page_id):
-    page = Page.objects.get(id=page_id)
+    page = get_object_or_404(Page, id=page_id)
+    page_perms = page.permissions_for_user(request.user)
+    if not page_perms.can_copy():
+        raise PermissionDenied
 
     # Parent page defaults to parent of source page
     parent_page = page.get_parent()
 
-    # Check if the user has permission to publish subpages on the parent
-    can_publish = parent_page.permissions_for_user(request.user).can_publish_subpage()
-
     form_class = getattr(page.specific_class, "copy_form_class", CopyForm)
-    form = form_class(
-        request.POST or None, user=request.user, page=page, can_publish=can_publish
-    )
+    form = form_class(request.POST or None, user=request.user, page=page)
 
     next_url = get_valid_next_url_from_request(request)
 
@@ -52,9 +49,7 @@ def copy(request, page_id):
             keep_live = can_publish and form.cleaned_data.get("publish_copies")
 
             # Copy the page
-            # Note that only users who can publish in the new parent page can create an alias.
-            # This is because alias pages must always match their original page's state.
-            if can_publish and form.cleaned_data.get("alias"):
+            if form.cleaned_data.get("alias"):
                 action = CreatePageAliasAction(
                     page.specific,
                     recursive=form.cleaned_data.get("copy_subpages"),
diff --git a/wagtail/admin/views/pages/history.py b/wagtail/admin/views/pages/history.py
index 35330944b7..8b300af2aa 100644
--- a/wagtail/admin/views/pages/history.py
+++ b/wagtail/admin/views/pages/history.py
@@ -70,14 +70,6 @@ class PageHistoryView(GenericPageBreadcrumbsMixin, history.HistoryView):
     model = Page
     pk_url_kwarg = "page_id"
     permission_policy = page_permission_policy
-    any_permission_required = {
-        "add",
-        "change",
-        "publish",
-        "bulk_delete",
-        "lock",
-        "unlock",
-    }
     history_url_name = "wagtailadmin_pages:history"
     history_results_url_name = "wagtailadmin_pages:history_results"
     edit_url_name = "wagtailadmin_pages:edit"
@@ -87,7 +79,13 @@ class PageHistoryView(GenericPageBreadcrumbsMixin, history.HistoryView):
     revisions_unschedule_url_name = "wagtailadmin_pages:revisions_unschedule"
 
     def get_object(self):
-        return get_object_or_404(Page, id=self.pk).specific
+        page = get_object_or_404(self.model, id=self.pk).specific
+
+        perms = page.permissions_for_user(self.request.user)
+        if not (perms.can_publish() or perms.can_edit()):
+            raise PermissionDenied
+
+        return page
 
     def get_page_subtitle(self):
         return self.object.get_admin_display_title()
diff --git a/wagtail/admin/views/pages/revisions.py b/wagtail/admin/views/pages/revisions.py
index 06a44731a0..1d0ddba8e7 100644
--- a/wagtail/admin/views/pages/revisions.py
+++ b/wagtail/admin/views/pages/revisions.py
@@ -104,7 +104,13 @@ class RevisionsCompare(GenericPageBreadcrumbsMixin, RevisionsCompareView):
         return super().dispatch(request, *args, **kwargs)
 
     def get_object(self, queryset=None):
-        return get_object_or_404(Page, id=self.pk).specific
+        page = get_object_or_404(Page, id=self.pk).specific
+
+        perms = page.permissions_for_user(self.request.user)
+        if not (perms.can_publish() or perms.can_edit()):
+            raise PermissionDenied
+
+        return page
 
     def get_edit_handler(self):
         return self.object.get_edit_handler()
diff --git a/wagtail/api/v2/utils.py b/wagtail/api/v2/utils.py
index 8f78d8d383..08d1bd1f45 100644
--- a/wagtail/api/v2/utils.py
+++ b/wagtail/api/v2/utils.py
@@ -1,10 +1,11 @@
 from urllib.parse import urlsplit
 
 from django.conf import settings
+from django.db.models import Q
 from django.utils.encoding import force_str
 
 from wagtail.coreutils import resolve_model_string
-from wagtail.models import Page, Site
+from wagtail.models import Collection, CollectionViewRestriction, Page, Site
 
 
 class BadRequestError(Exception):
@@ -268,3 +269,31 @@ def parse_boolean(value):
         return False
     else:
         raise ValueError("expected 'true' or 'false', got '%s'" % value)
+
+
+def get_restricted_collection_ids(request):
+    """
+    Returns a set of collection IDs that are restricted for the given request.
+    """
+    restricted_root_collection_ids = {
+        restriction.collection_id
+        for restriction in CollectionViewRestriction.objects.all()
+        if not restriction.accept_request(request)
+    }
+
+    if not restricted_root_collection_ids:
+        return set()
+
+    restricted_collection_paths = Collection.objects.filter(
+        id__in=restricted_root_collection_ids
+    ).values_list("path", flat=True)
+
+    restricted_collection_filters = Q()
+    for path in restricted_collection_paths:
+        restricted_collection_filters |= Q(path__startswith=path)
+
+    return set(
+        Collection.objects.filter(restricted_collection_filters).values_list(
+            "id", flat=True
+        )
+    )
diff --git a/wagtail/contrib/forms/models.py b/wagtail/contrib/forms/models.py
index 352799216b..f0d8644583 100644
--- a/wagtail/contrib/forms/models.py
+++ b/wagtail/contrib/forms/models.py
@@ -229,6 +229,9 @@ class FormMixin:
 
         return FormSubmission
 
+    def get_submissions(self):
+        return self.get_submission_class()._default_manager.filter(page=self)
+
     def get_submissions_list_view_class(self):
         from .views import SubmissionsListView
 
diff --git a/wagtail/contrib/forms/views.py b/wagtail/contrib/forms/views.py
index 2a92e137cf..ffc686a608 100644
--- a/wagtail/contrib/forms/views.py
+++ b/wagtail/contrib/forms/views.py
@@ -133,8 +133,7 @@ class DeleteSubmissionsView(TemplateView):
     def get_queryset(self):
         """Returns a queryset for the selected submissions"""
         submission_ids = self.request.GET.getlist("selected-submissions")
-        submission_class = self.page.get_submission_class()
-        return submission_class._default_manager.filter(id__in=submission_ids)
+        return self.page.get_submissions().filter(id__in=submission_ids)
 
     def handle_delete(self, submissions):
         """Deletes the given queryset"""
@@ -242,9 +241,7 @@ class SubmissionsListView(SpreadsheetExportMixin, BaseListingView):
 
     def get_base_queryset(self):
         """Return queryset of form submissions"""
-        submission_class = self.form_page.get_submission_class()
-        queryset = submission_class._default_manager.filter(page=self.form_page)
-        return queryset
+        return self.form_page.get_submissions()
 
     def get_validated_ordering(self):
         """Return a dict of field names with ordering labels if ordering is valid"""
diff --git a/wagtail/contrib/simple_translation/views.py b/wagtail/contrib/simple_translation/views.py
index 3b62a54dda..437cbbb3ce 100644
--- a/wagtail/contrib/simple_translation/views.py
+++ b/wagtail/contrib/simple_translation/views.py
@@ -91,6 +91,7 @@ class SubmitTranslationView(SingleObjectMixin, TemplateView):
             raise PermissionDenied
 
         self.object = self.get_object()
+
         return super().dispatch(request, *args, **kwargs)
 
 
@@ -107,6 +108,9 @@ class SubmitPageTranslationView(SubmitTranslationView):
         if page.is_root():
             raise Http404
 
+        if not page.permissions_for_user(self.request.user).can_edit():
+            raise PermissionDenied
+
         return page
 
     def get_success_url(self, translated_page=None):
@@ -141,6 +145,11 @@ class SubmitSnippetTranslationView(SubmitTranslationView):
         if isinstance(object, DraftStateMixin):
             object = object.get_latest_revision_as_object()
 
+        if not model.snippet_viewset.permission_policy.user_has_permission_for_instance(
+            self.request.user, "change", object
+        ):
+            raise PermissionDenied
+
         return object
 
     def get_success_url(self, translated_snippet=None):
diff --git a/wagtail/documents/api/v2/views.py b/wagtail/documents/api/v2/views.py
index 5942ebef14..47470527f5 100644
--- a/wagtail/documents/api/v2/views.py
+++ b/wagtail/documents/api/v2/views.py
@@ -1,4 +1,5 @@
 from wagtail.api.v2.filters import FieldsFilter, OrderingFilter, SearchFilter
+from wagtail.api.v2.utils import get_restricted_collection_ids
 from wagtail.api.v2.views import BaseAPIViewSet
 
 from ... import get_document_model
@@ -21,3 +22,11 @@ class DocumentsAPIViewSet(BaseAPIViewSet):
     ]
     name = "documents"
     model = get_document_model()
+
+    def get_queryset(self):
+        # Exclude documents which aren't in visible collections
+        return (
+            super()
+            .get_queryset()
+            .exclude(collection__in=get_restricted_collection_ids(self.request))
+        )
diff --git a/wagtail/documents/views/chooser.py b/wagtail/documents/views/chooser.py
index 3ddccecf77..6158a0d50e 100644
--- a/wagtail/documents/views/chooser.py
+++ b/wagtail/documents/views/chooser.py
@@ -1,4 +1,5 @@
 from django import forms
+from django.core.exceptions import PermissionDenied
 from django.utils.functional import cached_property
 from django.utils.html import format_html
 from django.utils.translation import gettext_lazy as _
@@ -10,6 +11,7 @@ from wagtail.admin.views.generic.chooser import (
     BaseChooseView,
     ChooseResultsViewMixin,
     ChooseViewMixin,
+    ChosenMultipleViewMixin,
     ChosenResponseMixin,
     ChosenViewMixin,
     CreateViewMixin,
@@ -118,11 +120,34 @@ class DocumentChooseResultsView(
 
 
 class DocumentChosenView(ChosenViewMixin, DocumentChosenResponseMixin, View):
+    def get_object(self, pk):
+        item = super().get_object(pk)
+
+        if not permission_policy.user_has_permission_for_instance(
+            self.request.user, "choose", item
+        ):
+            raise PermissionDenied
+
+        return item
+
     def get(self, request, *args, pk, **kwargs):
         self.model = get_document_model()
         return super().get(request, *args, pk, **kwargs)
 
 
+class DocumentChosenMultipleView(
+    ChosenMultipleViewMixin, DocumentChosenResponseMixin, View
+):
+    def get_objects(self, pks):
+        return permission_policy.instances_user_has_any_permission_for(
+            self.request.user, ["choose"]
+        ).filter(pk__in=pks)
+
+    def get(self, request, *args, **kwargs):
+        self.model = get_document_model()
+        return super().get(request, *args, **kwargs)
+
+
 class DocumentChooserUploadView(
     CreateViewMixin, DocumentCreationFormMixin, DocumentChosenResponseMixin, View
 ):
@@ -175,6 +200,7 @@ class DocumentChooserViewSet(ChooserViewSet):
     choose_view_class = DocumentChooseView
     choose_results_view_class = DocumentChooseResultsView
     chosen_view_class = DocumentChosenView
+    chosen_multiple_view_class = DocumentChosenMultipleView
     create_view_class = DocumentChooserUploadView
     base_widget_class = BaseAdminDocumentChooser
     widget_telepath_adapter_class = DocumentChooserAdapter
diff --git a/wagtail/documents/views/serve.py b/wagtail/documents/views/serve.py
index 4910925921..1b9ab5af63 100644
--- a/wagtail/documents/views/serve.py
+++ b/wagtail/documents/views/serve.py
@@ -15,17 +15,6 @@ from wagtail.utils import sendfile_streaming_backend
 from wagtail.utils.sendfile import sendfile
 
 
-def document_etag(request, document_id, document_filename):
-    Document = get_document_model()
-    if hasattr(Document, "file_hash"):
-        return (
-            Document.objects.filter(id=document_id)
-            .values_list("file_hash", flat=True)
-            .first()
-        )
-
-
-@etag(document_etag)
 def serve(request, document_id, document_filename):
     Document = get_document_model()
     doc = get_object_or_404(Document, id=document_id)
@@ -74,44 +63,58 @@ def serve(request, document_id, document_filename):
         # backwards compatibility behaviour.
         return redirect(direct_url)
 
-    if local_path:
-        # Use wagtail.utils.sendfile to serve the file;
-        # this provides support for mimetypes, if-modified-since and django-sendfile backends
+    # Authentication checks have passed and we are serving the file directly (not redirecting).
+    # The remaining serve logic happens in an inner function which we wrap in the etag decorator
+    # to provide conditional GET support.
+
+    def get_etag(request):
+        try:
+            return doc.file_hash
+        except AttributeError:
+            return None
+
+    @etag(get_etag)
+    def serve_local(request):
+        if local_path:
+            # Use wagtail.utils.sendfile to serve the file;
+            # this provides support for mimetypes, if-modified-since and django-sendfile backends
+
+            sendfile_opts = {
+                "attachment": (doc.content_disposition != "inline"),
+                "attachment_filename": doc.filename,
+                "mimetype": doc.content_type,
+            }
+            if not hasattr(settings, "SENDFILE_BACKEND"):
+                # Fallback to streaming backend if user hasn't specified SENDFILE_BACKEND
+                sendfile_opts["backend"] = sendfile_streaming_backend.sendfile
+
+            response = sendfile(request, local_path, **sendfile_opts)
 
-        sendfile_opts = {
-            "attachment": (doc.content_disposition != "inline"),
-            "attachment_filename": doc.filename,
-            "mimetype": doc.content_type,
-        }
-        if not hasattr(settings, "SENDFILE_BACKEND"):
-            # Fallback to streaming backend if user hasn't specified SENDFILE_BACKEND
-            sendfile_opts["backend"] = sendfile_streaming_backend.sendfile
-
-        response = sendfile(request, local_path, **sendfile_opts)
+        else:
+            # We are using a storage backend which does not expose filesystem paths
+            # (e.g. storages.backends.s3boto.S3BotoStorage) AND the developer has not allowed
+            # redirecting to the file url directly.
+            # Fall back on pre-sendfile behaviour of reading the file content and serving it
+            # as a FileResponse
+            response = FileResponse(doc.file, doc.content_type)
 
-    else:
-        # We are using a storage backend which does not expose filesystem paths
-        # (e.g. storages.backends.s3boto.S3BotoStorage) AND the developer has not allowed
-        # redirecting to the file url directly.
-        # Fall back on pre-sendfile behaviour of reading the file content and serving it
-        # as a FileResponse
-        response = FileResponse(doc.file, doc.content_type)
+            # set filename and filename* to handle non-ascii characters in filename
+            # see https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Content-Disposition
+            response["Content-Disposition"] = doc.content_disposition
 
-        # set filename and filename* to handle non-ascii characters in filename
-        # see https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Content-Disposition
-        response["Content-Disposition"] = doc.content_disposition
+            # FIXME: storage backends are not guaranteed to implement 'size'
+            response["Content-Length"] = doc.file.size
 
-        # FIXME: storage backends are not guaranteed to implement 'size'
-        response["Content-Length"] = doc.file.size
+        # Add a CSP header to prevent inline execution
+        if getattr(settings, "WAGTAILDOCS_BLOCK_EMBEDDED_CONTENT", True):
+            response["Content-Security-Policy"] = "default-src 'none'"
 
-    # Add a CSP header to prevent inline execution
-    if getattr(settings, "WAGTAILDOCS_BLOCK_EMBEDDED_CONTENT", True):
-        response["Content-Security-Policy"] = "default-src 'none'"
+        # Prevent browsers from auto-detecting the content-type of a document
+        response["X-Content-Type-Options"] = "nosniff"
 
-    # Prevent browsers from auto-detecting the content-type of a document
-    response["X-Content-Type-Options"] = "nosniff"
+        return response
 
-    return response
+    return serve_local(request)
 
 
 def authenticate_with_password(request, restriction_id):
diff --git a/wagtail/images/api/v2/views.py b/wagtail/images/api/v2/views.py
index b721863ecc..7d54d054a2 100644
--- a/wagtail/images/api/v2/views.py
+++ b/wagtail/images/api/v2/views.py
@@ -1,4 +1,5 @@
 from wagtail.api.v2.filters import FieldsFilter, OrderingFilter, SearchFilter
+from wagtail.api.v2.utils import get_restricted_collection_ids
 from wagtail.api.v2.views import BaseAPIViewSet
 
 from ... import get_image_model
@@ -21,3 +22,11 @@ class ImagesAPIViewSet(BaseAPIViewSet):
     ]
     name = "images"
     model = get_image_model()
+
+    def get_queryset(self):
+        # Exclude images which aren't in visible collections
+        return (
+            super()
+            .get_queryset()
+            .exclude(collection__in=get_restricted_collection_ids(self.request))
+        )
diff --git a/wagtail/images/forms.py b/wagtail/images/forms.py
index b7d4594488..13dca99ada 100644
--- a/wagtail/images/forms.py
+++ b/wagtail/images/forms.py
@@ -2,6 +2,7 @@ import json
 
 from django import forms
 from django.conf import settings
+from django.db import models
 from django.forms.models import modelform_factory
 from django.utils.text import capfirst
 from django.utils.translation import gettext as _
@@ -181,17 +182,15 @@ class ImageInsertionForm(forms.Form):
 
 
 class URLGeneratorForm(forms.Form):
-    filter_method = forms.ChoiceField(
-        label=_("Filter"),
-        choices=(
-            ("original", _("Original size")),
-            ("width", _("Resize to width")),
-            ("height", _("Resize to height")),
-            ("min", _("Resize to min")),
-            ("max", _("Resize to max")),
-            ("fill", _("Resize to fill")),
-        ),
-    )
+    class FilterChoices(models.TextChoices):
+        ORIGINAL = "original", _("Original size")
+        WIDTH = "width", _("Resize to width")
+        HEIGHT = "height", _("Resize to height")
+        MIN = "min", _("Resize to min")
+        MAX = "max", _("Resize to max")
+        FILL = "fill", _("Resize to fill")
+
+    filter_method = forms.ChoiceField(label=_("Filter"), choices=FilterChoices.choices)
     width = forms.IntegerField(
         label=_("Width"),
         min_value=0,
diff --git a/wagtail/images/views/chooser.py b/wagtail/images/views/chooser.py
index 9dbed02f59..4ef2d664c9 100644
--- a/wagtail/images/views/chooser.py
+++ b/wagtail/images/views/chooser.py
@@ -1,4 +1,5 @@
 from django.conf import settings
+from django.core.exceptions import PermissionDenied
 from django.shortcuts import get_object_or_404
 from django.template.loader import render_to_string
 from django.urls import path, reverse
@@ -153,12 +154,27 @@ class ImageChooseResultsView(
 
 
 class ImageChosenView(ChosenViewMixin, ImageChosenResponseMixin, View):
+    def get_object(self, pk):
+        item = super().get_object(pk)
+
+        if not permission_policy.user_has_permission_for_instance(
+            self.request.user, "choose", item
+        ):
+            raise PermissionDenied
+
+        return item
+
     def get(self, request, *args, pk, **kwargs):
         self.model = get_image_model()
         return super().get(request, *args, pk, **kwargs)
 
 
 class ImageChosenMultipleView(ChosenMultipleViewMixin, ImageChosenResponseMixin, View):
+    def get_objects(self, pks):
+        return permission_policy.instances_user_has_any_permission_for(
+            self.request.user, ["choose"]
+        ).filter(pk__in=pks)
+
     def get(self, request, *args, **kwargs):
         self.model = get_image_model()
         return super().get(request, *args, **kwargs)
diff --git a/wagtail/images/views/images.py b/wagtail/images/views/images.py
index ed95be5e84..d3d54e70b5 100644
--- a/wagtail/images/views/images.py
+++ b/wagtail/images/views/images.py
@@ -3,7 +3,7 @@ from tempfile import SpooledTemporaryFile
 
 from django.conf import settings
 from django.core.exceptions import PermissionDenied
-from django.http import FileResponse, HttpResponse, JsonResponse
+from django.http import FileResponse, HttpResponseBadRequest, JsonResponse
 from django.shortcuts import get_object_or_404
 from django.urls import reverse
 from django.urls.exceptions import NoReverseMatch
@@ -290,19 +290,34 @@ class GenerateURLView(View):
 def preview(request, image_id, filter_spec):
     image = get_object_or_404(get_image_model(), id=image_id)
 
+    if not permission_policy.user_has_permission_for_instance(
+        request.user, "change", image
+    ):
+        raise PermissionDenied
+
     try:
-        # Temporary image needs to be an instance that Willow can run optimizers on
-        temp_image = SpooledTemporaryFile(max_size=settings.FILE_UPLOAD_MAX_MEMORY_SIZE)
-        image = Filter(spec=filter_spec).run(image, temp_image)
-        temp_image.seek(0)
-        response = FileResponse(temp_image)
-        response["Content-Type"] = "image/" + image.format_name
-        return response
+        image_filter = Filter(spec=filter_spec)
+        allowed_operations = URLGeneratorForm.FilterChoices.values
+        if any(
+            operation.method not in allowed_operations
+            for operation in image_filter.operations
+        ):
+            return HttpResponseBadRequest(
+                "Invalid filter spec: " + filter_spec, content_type="text/plain"
+            )
     except InvalidFilterSpecError:
-        return HttpResponse(
-            "Invalid filter spec: " + filter_spec, content_type="text/plain", status=400
+        return HttpResponseBadRequest(
+            "Invalid filter spec: " + filter_spec, content_type="text/plain"
         )
 
+    # Temporary image needs to be an instance that Willow can run optimizers on
+    temp_image = SpooledTemporaryFile(max_size=settings.FILE_UPLOAD_MAX_MEMORY_SIZE)
+    image = image_filter.run(image, temp_image)
+    temp_image.seek(0)
+    response = FileResponse(temp_image)
+    response["Content-Type"] = "image/" + image.format_name
+    return response
+
 
 class DeleteView(generic.DeleteView):
     model = get_image_model()
diff --git a/wagtail/models/pages.py b/wagtail/models/pages.py
index da0a8d92ab..4c17dd38b7 100644
--- a/wagtail/models/pages.py
+++ b/wagtail/models/pages.py
@@ -2289,7 +2289,7 @@ class PagePermissionTester:
         return self.can_delete(ignore_bulk=True)
 
     def can_copy(self):
-        return not self.page_is_root
+        return self.can_edit()
 
     def can_move_to(self, destination):
         # reject the logically impossible cases first
@@ -2336,6 +2336,9 @@ class PagePermissionTester:
             return True
 
     def can_copy_to(self, destination, recursive=False):
+        if not self.can_copy():
+            return False
+
         # reject the logically impossible cases first
         # recursive can't copy to the same tree otherwise it will be on infinite loop
         if recursive and (
@@ -2358,14 +2361,7 @@ class PagePermissionTester:
         # Inspect permissions on the destination
         destination_perms = destination.permissions_for_user(self.user)
 
-        if not destination.specific_class.creatable_subpage_models():
-            return False
-
-        # we always need at least add permission in the target
-        if "add" not in destination_perms.permissions:
-            return False
-
-        return True
+        return destination_perms.can_add_subpage()
 
     def can_view_revisions(self):
         return not self.page_is_root
CYBERSWEEP_FULL_FIX_EOF
