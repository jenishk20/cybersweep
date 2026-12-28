#!/bin/bash
# Oracle: stacked maintainers' security fixes applied directly to the release checkout.
set -euo pipefail
cd /django-cms
git apply --binary --whitespace=nowarn <<'CYBERSWEEP_FULL_FIX_EOF'
diff --git a/cms/admin/forms.py b/cms/admin/forms.py
index fe218098d..9ad5fb3f3 100644
--- a/cms/admin/forms.py
+++ b/cms/admin/forms.py
@@ -21,7 +21,7 @@ from cms.constants import PAGE_TYPES_ID, ROOT_USER_LEVEL
 from cms.exceptions import PluginLimitReached
 from cms.extensions import extension_pool
 from cms.forms.fields import PageSmartLinkField
-from cms.forms.validators import validate_relative_url, validate_url_uniqueness
+from cms.forms.validators import validate_path, validate_relative_url, validate_url_uniqueness
 from cms.forms.widgets import (
     AppHookSelect,
     ApplicationConfigSelect,
@@ -51,8 +51,16 @@ from cms.utils.compat.warnings import RemovedInDjangoCMS51Warning
 from cms.utils.conf import get_cms_setting
 from cms.utils.i18n import get_language_list, get_site_language_from_request
 from cms.utils.page import get_clean_username
+from cms.utils.page_permissions import (
+    user_can_add_page,
+    user_can_add_subpage,
+    user_can_change_page,
+    user_can_view_page,
+)
 from cms.utils.permissions import (
     get_current_user,
+    get_grantable_global_permissions,
+    get_model_permission_codename,
     get_subordinate_groups,
     get_subordinate_users,
     get_user_permission_level,
@@ -268,6 +276,7 @@ class AddPageForm(BasePageContentForm):
     content_defaults = {
         "in_navigation": get_cms_setting("DEFAULT_IN_NAVIGATION"),
     }
+    source_permission_denied = _("You do not have permission to use this page type.")
 
     class Meta:
         model = PageContent
@@ -276,16 +285,15 @@ class AddPageForm(BasePageContentForm):
     def __init__(self, *args, **kwargs):
         super().__init__(*args, **kwargs)
 
+        page_field = self.fields.get("cms_page")
+        if page_field:
+            page_field.queryset = page_field.queryset.filter(site=self._site)
+
         source_field = self.fields.get("source")
 
         if not source_field or source_field.widget.is_hidden:
             return
 
-        page_field = self.fields.get("cms_page")
-
-        if page_field:
-            page_field.queryset = page_field.queryset.filter(site=self._site)
-
         root_page = PageType.get_root_page(site=self._site)
 
         if root_page:
@@ -294,8 +302,13 @@ class AddPageForm(BasePageContentForm):
             titles = PageContent.objects.filter(page__in=descendants, language=self._language)
             choices = [("", "---------")]
             choices.extend((title.page_id, title.title) for title in titles)
+            # Narrow the queryset and not just the choices: ``source`` is validated
+            # against the queryset, which otherwise spans the page types of every
+            # site, while the choices are merely what the widget renders.
+            source_field.queryset = descendants
             source_field.choices = choices
         else:
+            source_field.queryset = source_field.queryset.none()
             choices = []
 
         if len(choices) < 2:
@@ -309,6 +322,12 @@ class AddPageForm(BasePageContentForm):
             # addressed first.
             return data
 
+        if data.get("cms_page") and data.get("source"):
+            # Translations reuse an existing page and skip from_source(), where
+            # the source's view restrictions are preserved before copying content.
+            self.add_error("source", _("A source page cannot be used when adding a translation."))
+            return data
+
         parent_page = data.get("parent_page")
         if parent_page:
             slug = data["slug"]
@@ -331,12 +350,46 @@ class AddPageForm(BasePageContentForm):
             data["path"] = path
         return data
 
+    def clean_source(self):
+        source = self.cleaned_data.get("source")
+        # ``source`` is a hidden field whose value is fully controlled by the
+        # client on POST and ``has_add_permission`` only checks that the user may
+        # create *a* page, not that they may read ``source`` -- whose placeholders,
+        # plugins and extensions ``save()`` copies into the new page.
+        if source and not user_can_view_page(self._user, source, site=source.site):
+            raise ValidationError(self.source_permission_denied)
+        return source
+
     def clean_parent_page(self):
         parent_page = self.cleaned_data.get("parent_page")
         if parent_page and parent_page.site_id != self._site.pk:
             raise ValidationError("Site doesn't match the parent's page site")
+
+        if self.cleaned_data.get("cms_page"):
+            # A translation is added to an existing page, the parent is not used.
+            # ``clean_cms_page`` checks the permission on that page instead.
+            return parent_page
+
+        # ``parent_page`` is a hidden field whose value is fully controlled by the
+        # client on POST, while ``has_add_permission`` only validated the parent
+        # taken from the query string. Re-check the permission against the parent
+        # the page is actually created under -- this is to prevent people from
+        # possible form-hacking.
+        if parent_page:
+            has_perm = user_can_add_subpage(self._user, target=parent_page, site=self._site)
+        else:
+            has_perm = user_can_add_page(self._user, site=self._site)
+
+        if not has_perm:
+            raise ValidationError(_("You do not have permission to add a page here."))
         return parent_page
 
+    def clean_cms_page(self):
+        page = self.cleaned_data.get("cms_page")
+        if page and not user_can_change_page(self._user, page, site=page.site):
+            raise ValidationError(_("You do not have permission to change this page."))
+        return page
+
     def create_translation(self, page, main_language_page_content_template=None):
         data = self.cleaned_data
         title_kwargs = {
@@ -375,6 +428,10 @@ class AddPageForm(BasePageContentForm):
             user=self._user,
         )
         new_page.update(is_page_type=False)
+        # ``Page.copy()`` is called with ``permissions=False``, so a copy of a
+        # view-restricted source would be world-readable. Carry the source's view
+        # restrictions -- its own and the ones it inherits -- over to the copy.
+        new_page.apply_view_restrictions(source.get_view_restrictions(), user=self._user)
         return new_page
 
     def get_template(self):
@@ -512,12 +569,38 @@ class AddPageTypeForm(AddPageForm):
 
 
 class DuplicatePageForm(AddPageForm):
+    source_permission_denied = _("You do not have permission to copy this page.")
+
     source = forms.ModelChoiceField(
         queryset=Page.objects.all(),
         required=True,
         widget=forms.HiddenInput(),
     )
 
+    def clean_source(self):
+        source = self.cleaned_data.get("source")
+        # ``source`` is a hidden field whose value is fully controlled by the
+        # client on POST and whose queryset spans every page on every site.
+        # ``has_add_permission`` only checks that the user may create *a* page,
+        # not that they may read ``source``. Without an explicit object-level
+        # check, a staff user with only "add page" rights could duplicate (and
+        # thereby read the plugin content of) any page -- bypassing per-page
+        # view restrictions and multi-site isolation (CWE-639 / CWE-862).
+        # ``copy(..., permissions=False)`` even strips the source's view
+        # restrictions, leaving the copy fully readable. Require that the user
+        # is actually allowed to view the page they are copying.
+        if source and not user_can_view_page(self._user, source, site=source.site):
+            raise ValidationError(self.source_permission_denied)
+        return source
+
+    def from_source(self, source, parent=None):
+        new_page = super().from_source(source, parent=parent)
+        # ``Page.copy()`` is called with ``permissions=False``, so a duplicate of
+        # a view-restricted page would be world-readable. Carry the source's view
+        # restrictions -- its own and the ones it inherits -- over to the copy.
+        new_page.apply_view_restrictions(source.get_view_restrictions(), user=self._user)
+        return new_page
+
 
 class ChangePageForm(BasePageContentForm):
     overwrite_url = forms.CharField(
@@ -605,6 +688,15 @@ class ChangePageForm(BasePageContentForm):
     def _language(self):
         return self.instance.language
 
+    def clean_overwrite_url(self):
+        path = (self.cleaned_data.get("overwrite_url") or "").strip("/")
+        if path:
+            # Validate the characters here rather than in ``clean()``: that method returns early
+            # for the home page and for pages without a reachable path, but the value is persisted
+            # either way and becomes the live url as soon as the page stops being home.
+            validate_path(path)
+        return self.cleaned_data["overwrite_url"]
+
     def clean(self):
         data = super().clean()
 
@@ -1003,8 +1095,8 @@ class MovePageForm(PageTreeForm):
         # The user is moving from right to left.
         return target_page, "left"
 
-    def move_page(self):
-        self.page.move_page(*self.get_tree_options())
+    def move_page(self, user=None):
+        self.page.move_page(*self.get_tree_options(), user=user)
 
     def _determine_new_parent(self, target_page, position):
         if position in ("first-child", "last-child"):
@@ -1220,6 +1312,21 @@ class ViewRestrictionInlineAdminForm(BasePermissionAdminForm):
 
 
 class GlobalPagePermissionAdminForm(BasePermissionAdminForm):
+    """Admin form for site-wide page permissions.
+
+    Unlike :class:`PagePermissionInlineAdminForm`, whose admin restricts the
+    rendered ``can_*`` flags in ``PagePermissionInlineAdmin.get_formset``, this
+    form is the only place where the "a manager cannot hand out rights they do
+    not hold themselves" invariant (see ``docs/explanation/permissions.rst``)
+    can be enforced for :class:`~cms.models.GlobalPagePermission`.
+
+    Without it, a delegate whose sole elevated right is ``can_change_permissions``
+    could grant themselves ``can_publish``, ``can_delete``,
+    ``can_change_advanced_settings`` and ``can_move_page`` site-wide (CWE-269).
+    """
+
+    _current_user = None
+
     class Meta:
         fields = [
             "user",
@@ -1236,6 +1343,73 @@ class GlobalPagePermissionAdminForm(BasePermissionAdminForm):
         ]
         model = GlobalPagePermission
 
+    def __init__(self, *args, **kwargs):
+        super().__init__(*args, **kwargs)
+
+        if not self.instance.pk:
+            return
+
+        # ``GlobalPagePermissionAdmin.get_form`` excludes the flags the manager
+        # may not grant, and ``BasePermissionAdminForm`` then blanks every
+        # excluded flag on the instance. That is right for a new row -- several
+        # ``can_*`` flags default to ``True`` on the model -- but on an existing
+        # one it would silently *revoke* rights the manager is equally
+        # unauthorized to touch, so restore the stored values here.
+        stored = (
+            self._meta.model._base_manager.filter(pk=self.instance.pk)
+            .values(*self._meta.model.get_all_permissions())
+            .first()
+        )
+        for field, value in (stored or {}).items():
+            if field not in self.fields:
+                setattr(self.instance, field, value)
+
+    def clean(self):
+        cleaned_data = super().clean()
+
+        user = self._current_user or get_current_user()
+        if user is None:
+            # No acting user means the form is used outside an admin request --
+            # a script, data migration or test -- where there is no privilege
+            # boundary to enforce. ``GlobalPagePermissionAdmin.get_form`` always
+            # sets ``_current_user``, so the admin never takes this path.
+            return cleaned_data
+
+        # ``sites`` is excluded from ``cleaned_data`` when it failed validation;
+        # falling back to "all sites" then applies the strictest check.
+        site_ids = [site.pk for site in cleaned_data.get("sites") or []]
+        grantable = get_grantable_global_permissions(user, site_ids)
+
+        if "can_change_permissions" not in grantable:
+            # ``has_add_permission`` only checks the current site; a manager must
+            # be allowed to manage permissions on every site the grant covers.
+            self.add_error(
+                "sites" if "sites" in self.fields else None,
+                forms.ValidationError(
+                    _("You cannot manage permissions on every selected site."),
+                    code="sites_not_managed",
+                ),
+            )
+            return cleaned_data
+
+        for field in self._meta.model.get_all_permissions():
+            # Fields absent from the form were already excluded as ungrantable
+            # on any site; this catches the narrower case of a flag the manager
+            # holds on one site being granted for another.
+            if field in self.fields and cleaned_data.get(field) and field not in grantable:
+                self.add_error(
+                    field,
+                    forms.ValidationError(
+                        _(
+                            'You cannot grant "%(permission)s" because you do not hold it '
+                            "yourself on every selected site."
+                        ),
+                        code="permission_not_held",
+                        params={"permission": self.fields[field].label or field},
+                    ),
+                )
+        return cleaned_data
+
 
 class GenericCmsPermissionForm(forms.ModelForm):
     """Generic form for User & Group permissions in cms"""
@@ -1256,6 +1430,11 @@ class GenericCmsPermissionForm(forms.ModelForm):
     can_change_pagepermission = forms.BooleanField(label=_("Change"), required=False)
     can_delete_pagepermission = forms.BooleanField(label=_("Delete"), required=False)
 
+    # Maps the ``can_<action>_<name>`` permission fields to the model whose
+    # permission they grant. Mirrors ``save_permissions`` and the fieldsets
+    # rendered by ``PageUserGroupAdmin``/``PageUserAdmin``.
+    _permission_models = ((Page, "page"), (PageUser, "pageuser"), (PagePermission, "pagepermission"))
+
     def __init__(self, *args, **kwargs):
         instance = kwargs.get("instance")
         initial = kwargs.get("initial") or {}
@@ -1313,6 +1492,33 @@ class GenericCmsPermissionForm(forms.ModelForm):
                 )
                 raise ValidationError(message)
 
+        # Enforce "nobody can grant more than they have" at the data layer.
+        self._drop_unauthorized_permissions(data)
+        return data
+
+    def _drop_unauthorized_permissions(self, data):
+        """Remove ``can_*`` entries the current manager is not allowed to manage.
+
+        ``PageUserGroupAdmin.get_fieldsets`` only *renders* the permission
+        checkboxes the manager actually holds, but the ``can_*`` fields are
+        declared on this form and therefore stay in ``base_fields`` regardless
+        of the admin's ``fields=`` restriction. A crafted POST can set the
+        hidden ones, and ``save_permissions`` would then grant them -- letting a
+        delegated manager escalate a group beyond their own rights (CWE-269).
+        Dropping the unauthorized entries here means they are neither granted
+        nor revoked, so any existing value the manager may not touch is left
+        untouched as well.
+        """
+        user = self._current_user
+        for model, name in self._permission_models:
+            for action in ("add", "change", "delete"):
+                field = f"can_{action}_{name}"
+                if field not in self.fields:
+                    continue
+                if user is None or not user.has_perm(get_model_permission_codename(model, action)):
+                    data.pop(field, None)
+        return data
+
     def populate_initials(self, obj):
         """Read out permissions from permission system."""
         initials = {}
diff --git a/cms/admin/pageadmin.py b/cms/admin/pageadmin.py
index 0b519b4a2..ef09ac9f7 100644
--- a/cms/admin/pageadmin.py
+++ b/cms/admin/pageadmin.py
@@ -35,6 +35,7 @@ from django.template.response import SimpleTemplateResponse, TemplateResponse
 from django.urls import re_path
 from django.utils.decorators import method_decorator
 from django.utils.encoding import force_str
+from django.utils.html import format_html
 from django.utils.safestring import mark_safe
 from django.utils.text import capfirst
 from django.utils.translation import gettext as _
@@ -120,15 +121,22 @@ class PageDeleteMessageMixin:
                 item = recursively_remove(obj)
                 if isinstance(item, str):
                     if obj.startswith(f"{capfirst(Page._meta.verbose_name)}: "):
+                        # ``Page`` is registered in the admin, so Django built this entry with
+                        # ``format_html()`` as ``Page: <a href="...">title</a>``: the title inside the
+                        # anchor is already escaped and must not be escaped a second time.
                         text = re.findall(r">(.*)<", obj)
                         if text:
-                            result.append(mark_safe("<b>" + text[0] + "</b>"))
+                            result.append(format_html("<b>{}</b>", mark_safe(text[0])))
                         else:
+                            # No admin link, so this is Django's raw ``"Page: %s" % obj`` string.
                             result.append(
-                                mark_safe("<b>" + item.removeprefix(f"{capfirst(Page._meta.verbose_name)}: ") + "</b>")
+                                format_html("<b>{}</b>", item.removeprefix(f"{capfirst(Page._meta.verbose_name)}: "))
                             )
                     elif obj.startswith(f"{capfirst(PageUrl._meta.verbose_name)}: "):
-                        result.insert(0, mark_safe(item.removeprefix(f"{capfirst(PageUrl._meta.verbose_name)}: ")))
+                        # ``PageUrl`` has no admin, so Django returns the raw, unescaped
+                        # ``"Page url: %s" % obj`` string. The path is author-controlled (it can be set
+                        # through "Overwrite URL"), so it must not be marked safe (CWE-79).
+                        result.insert(0, escape(item.removeprefix(f"{capfirst(PageUrl._meta.verbose_name)}: ")))
                 elif item:
                     result.append(item)
             return result
@@ -566,6 +574,18 @@ class PageAdmin(PageDeleteMessageMixin, admin.ModelAdmin):
             message = _("Error! You don't have permissions to move this page. Please reload the page")
             return jsonify_request(HttpResponseForbidden(message))
 
+        # The whole subtree moves along, so authorize the whole subtree: the
+        # destination may grant access that the source did not.
+        target_page, position = form.get_tree_options()
+        if position in ("first-child", "last-child"):
+            parent_page = target_page
+        else:
+            parent_page = target_page.parent if target_page else None
+
+        if not page_permissions.user_can_move_descendants(user, page, page.site, parent_page):
+            message = _("Error! You don't have permissions to move this page. Please reload the page")
+            return jsonify_request(HttpResponseForbidden(message))
+
         operation_token = send_pre_page_operation(
             request=request,
             operation=operations.MOVE_PAGE,
@@ -573,7 +593,7 @@ class PageAdmin(PageDeleteMessageMixin, admin.ModelAdmin):
             sender=self.model,
         )
 
-        form.move_page()
+        form.move_page(user=user)
 
         send_post_page_operation(
             request=request,
@@ -665,6 +685,16 @@ class PageAdmin(PageDeleteMessageMixin, admin.ModelAdmin):
             # User can only copy / paste a page if he has permission to add a page
             can_copy_page = page_permissions.user_can_add_page(user, site)
 
+        if can_copy_page:
+            target_page, position = form.get_tree_options()
+            if position in ("first-child", "last-child"):
+                parent_page = target_page
+            else:
+                parent_page = target_page.parent if target_page else None
+            can_copy_page = page_permissions.user_can_copy_descendants(
+                user, page, site, parent_page, form.cleaned_data["copy_permissions"]
+            )
+
         if not can_copy_page:
             message = _("Error! You don't have permissions to copy this page.")
             return jsonify_request(HttpResponseForbidden(message))
diff --git a/cms/admin/permissionadmin.py b/cms/admin/permissionadmin.py
index 007cffb9f..923da2eae 100644
--- a/cms/admin/permissionadmin.py
+++ b/cms/admin/permissionadmin.py
@@ -145,17 +145,65 @@ class GlobalPagePermissionAdmin(admin.ModelAdmin):
             filter_copy.remove('user')
         return filter_copy
 
+    def get_exclude(self, request, obj=None):
+        """Offer only the ``can_*`` flags the acting user may hand out.
+
+        Mirrors ``PagePermissionInlineAdmin.get_formset``: a manager must not be
+        able to grant -- to themselves or anyone else -- a right they do not hold
+        (CWE-269). Excluding the field keeps it out of the rendered form *and*
+        out of a crafted POST. Whether a flag the manager holds on some site may
+        be granted for the sites actually picked is settled in the form's
+        ``clean()``, once ``sites`` is known.
+        """
+        exclude = list(super().get_exclude(request, obj) or [])
+        grantable = permissions.get_grantable_global_permissions(request.user)
+        exclude.extend(
+            field for field in GlobalPagePermission.get_all_permissions()
+            if field not in grantable and field not in exclude
+        )
+        return exclude
+
+    def get_form(self, request, obj=None, **kwargs):
+        form_class = super().get_form(request, obj, **kwargs)
+        # The form caps each granted flag to the sites the manager holds it on,
+        # so it needs to know who is acting. ``modelform_factory`` returns a
+        # fresh subclass per call, so this is per-request state rather than
+        # shared mutation of the declared form class.
+        form_class._current_user = request.user
+        return form_class
+
     def has_add_permission(self, request):
         site = Site.objects.get_current(request)
         return permissions.user_can_add_global_permissions(request.user, site)
 
     def has_change_permission(self, request, obj=None):
         site = Site.objects.get_current(request)
-        return permissions.user_can_change_global_permissions(request.user, site)
+        return (
+            permissions.user_can_change_global_permissions(request.user, site)
+            and self._can_manage_grant(request, obj)
+        )
 
     def has_delete_permission(self, request, obj=None):
         site = Site.objects.get_current(request)
-        return permissions.user_can_delete_global_permissions(request.user, site)
+        return (
+            permissions.user_can_delete_global_permissions(request.user, site)
+            and self._can_manage_grant(request, obj)
+        )
+
+    def _can_manage_grant(self, request, obj):
+        """Only let a manager edit or delete a grant they could have created.
+
+        A grant for a site the manager may not manage permissions on, or holding
+        flags they may not hand out on its sites, is out of reach: its ``user``,
+        ``group`` and ``sites`` would otherwise let them move those flags to
+        themselves or to other sites (CWE-269).
+        """
+        if obj is None:
+            return True
+        held = {flag for flag in GlobalPagePermission.get_all_permissions() if getattr(obj, flag)}
+        site_ids = list(obj.sites.values_list("pk", flat=True))
+        grantable = permissions.get_grantable_global_permissions(request.user, site_ids)
+        return "can_change_permissions" in grantable and held <= grantable
 
     @classproperty
     def raw_id_fields(cls):
diff --git a/cms/admin/placeholderadmin.py b/cms/admin/placeholderadmin.py
index 667a53ece..906c5b9ef 100644
--- a/cms/admin/placeholderadmin.py
+++ b/cms/admin/placeholderadmin.py
@@ -362,6 +362,21 @@ class PlaceholderAdmin(BaseEditableAdminMixin, admin.ModelAdmin):
     def has_copy_from_clipboard_permission(self, request, placeholder, plugins):
         return placeholder.has_add_plugins_permission(request.user, plugins)
 
+    def has_paste_from_source_permission(self, request, source_placeholder, plugins):
+        # Pasting reads the plugins from the placeholder they are pasted from,
+        # so a user without access to that placeholder must not be able to
+        # exfiltrate its content into a placeholder they do control.
+        clipboard = request.toolbar.clipboard
+
+        if clipboard and source_placeholder.pk == clipboard.pk:
+            # Pasting from the user's own clipboard, which is what this
+            # operation is for. A user may always read their own clipboard.
+            return True
+
+        if not source_placeholder.has_add_plugins_permission(request.user, plugins):
+            return False
+        return source_placeholder.check_source(request.user)
+
     def has_copy_from_placeholder_permission(self, request, source_placeholder, target_placeholder, plugins):
         if not source_placeholder.has_add_plugins_permission(request.user, plugins):
             return False
@@ -533,11 +548,23 @@ class PlaceholderAdmin(BaseEditableAdminMixin, admin.ModelAdmin):
             language=source_language,
         )
         old_plugins = [source_plugin] + list(source_plugin.get_descendants())
+        source_placeholder = source_plugin.placeholder
 
         if not self.has_copy_plugins_permission(request, old_plugins):
             message = _('You do not have permission to copy these plugins.')
             raise PermissionDenied(message)
 
+        # Check source-side permission as well: copying reads the source
+        # plugins, so a user without access to the source placeholder must not
+        # be able to exfiltrate its content into their clipboard.
+        if not source_placeholder.has_add_plugins_permission(request.user, old_plugins):
+            message = _('You do not have permission to copy these plugins.')
+            raise PermissionDenied(message)
+
+        if not source_placeholder.check_source(request.user):
+            message = _('You do not have permission to copy these plugins.')
+            raise PermissionDenied(message)
+
         if not target_placeholder.check_source(request.user):
             message = _('You do not have permission to copy these plugins.')
             raise PermissionDenied(message)
@@ -563,6 +590,17 @@ class PlaceholderAdmin(BaseEditableAdminMixin, admin.ModelAdmin):
             message = _('You do not have permission to copy this placeholder.')
             raise PermissionDenied(message)
 
+        # Check source-side permission as well: copying reads the source
+        # plugins, so a user without access to the source placeholder must not
+        # be able to exfiltrate its content into their clipboard.
+        if not source_placeholder.has_add_plugins_permission(request.user, old_plugins):
+            message = _('You do not have permission to copy this placeholder.')
+            raise PermissionDenied(message)
+
+        if not source_placeholder.check_source(request.user):
+            message = _('You do not have permission to copy this placeholder.')
+            raise PermissionDenied(message)
+
         if not target_placeholder.check_source(request.user):
             message = _('You do not have permission to copy this placeholder.')
             raise PermissionDenied(message)
@@ -741,27 +779,57 @@ class PlaceholderAdmin(BaseEditableAdminMixin, admin.ModelAdmin):
             except PluginLimitReached as er:
                 return HttpResponseBadRequest(er)
 
-        # True if the plugin is not being moved from the clipboard
-        # to a placeholder or from a placeholder to the clipboard.
-        move_a_plugin = not move_a_copy and not move_to_clipboard
-
         if parent_id and plugin.parent_id != parent_id:
             target_pl = placeholder or plugin.placeholder
 
-            if move_a_plugin:
-                target_parent = get_object_or_404(
-                    CMSPlugin,
-                    pk=parent_id,
-                    language=target_language,
-                    placeholder=target_pl,
-                )
-            else:
-                target_parent = get_object_or_404(CMSPlugin, pk=parent_id)
-        elif parent_id:
-            target_parent = plugin.parent
+            # The new parent must live in the placeholder (and language) the
+            # plugin ends up in. This holds for pastes and cuts just as much as
+            # for moves: ``plugin_parent`` is client supplied, so an unscoped
+            # lookup would let a user name a plugin in a placeholder they have
+            # no permission for. That both parents the new plugin outside its
+            # own placeholder and returns the foreign parent's rendered subtree
+            # in the response.
+            target_parent = get_object_or_404(
+                CMSPlugin,
+                pk=parent_id,
+                language=target_language,
+                placeholder=target_pl,
+            )
+        elif parent_id and placeholder is None:
+            # ``plugin_parent`` names the plugin's current parent. Keeping it
+            # only makes sense while the plugin stays in its placeholder; the
+            # parent does not travel to another one. It is still looked up
+            # within the plugin's own placeholder and language: a relation
+            # pointing elsewhere (e.g., created before the lookup above was
+            # scoped) must not be trusted, or its subtree ends up in the
+            # response.
+            target_parent = get_object_or_404(
+                CMSPlugin,
+                pk=parent_id,
+                language=plugin.language,
+                placeholder=plugin.placeholder_id,
+            )
         else:
             target_parent = None
 
+        # Reparenting an existing plugin under itself or one of its own
+        # descendants would create a cycle in the plugin tree. The recursive
+        # descendant/ancestor queries would then loop indefinitely, stalling
+        # request handling (denial of service). Reject such moves.
+        # (Copies and cut-to-clipboard create new plugins, so they are safe.)
+        if (
+            target_parent
+            and not move_a_copy
+            and not move_to_clipboard
+            and (
+                target_parent.pk == plugin.pk
+                or target_parent.pk in plugin._get_descendants_ids()
+            )
+        ):
+            return HttpResponseBadRequest(
+                "A plugin cannot be moved inside itself or one of its descendants."
+            )
+
         old_parent = None
         fetch_tree = True
 
@@ -824,6 +892,13 @@ class PlaceholderAdmin(BaseEditableAdminMixin, admin.ModelAdmin):
                       target_placeholder, target_position, target_parent=None):
         plugins = [plugin] + list(plugin.get_descendants())
 
+        # Check the source side as well: the plugin is identified by a
+        # client-supplied id, so it is not necessarily one the user is allowed
+        # to read.
+        if not self.has_paste_from_source_permission(request, plugin.placeholder, plugins):
+            message = _("You have no permission to paste this plugin")
+            raise PermissionDenied(message)
+
         if not self.has_copy_from_clipboard_permission(request, target_placeholder, plugins):
             message = _("You have no permission to paste this plugin")
             raise PermissionDenied(message)
@@ -884,6 +959,15 @@ class PlaceholderAdmin(BaseEditableAdminMixin, admin.ModelAdmin):
                            target_placeholder, target_position):
         plugins = plugin.placeholder_ref.get_plugins_list()
 
+        # Check the source side as well: the plugin is identified by a
+        # client-supplied id, so it is not necessarily one the user is allowed
+        # to read. The plugins live in the reference placeholder, but that one
+        # is only reachable through the placeholder holding the reference
+        # plugin itself (normally the user's own clipboard).
+        if not self.has_paste_from_source_permission(request, plugin.placeholder, plugins):
+            message = _("You have no permission to paste this placeholder")
+            raise PermissionDenied(message)
+
         if not self.has_copy_from_clipboard_permission(request, target_placeholder, plugins):
             message = _("You have no permission to paste this placeholder")
             raise PermissionDenied(message)
diff --git a/cms/admin/useradmin.py b/cms/admin/useradmin.py
index ba08f2c2f..bf2ce4c94 100644
--- a/cms/admin/useradmin.py
+++ b/cms/admin/useradmin.py
@@ -2,8 +2,10 @@ from copy import deepcopy
 
 from django.contrib import admin
 from django.contrib.admin import ModelAdmin, site
+from django.contrib.admin.utils import unquote
 from django.contrib.auth import get_user_model
 from django.contrib.sites.models import Site
+from django.core.exceptions import PermissionDenied
 from django.utils.translation import gettext
 
 from cms.admin.forms import PageUserChangeForm, PageUserGroupForm
@@ -98,6 +100,27 @@ class PageUserAdmin(GenericCmsPermissionAdmin, admin_class):
             fields = list(fields) + ['is_superuser']
         return fields
 
+    def has_change_permission(self, request, obj=None):
+        if obj is not None and obj.is_superuser and not request.user.is_superuser:
+            # Superusers are nobody's subordinate. get_queryset() already hides
+            # them, this guards the views that resolve an object by other means.
+            return False
+        return super().has_change_permission(request, obj)
+
+    def has_delete_permission(self, request, obj=None):
+        if obj is not None and obj.is_superuser and not request.user.is_superuser:
+            return False
+        return super().has_delete_permission(request, obj)
+
+    def user_change_password(self, request, id, form_url=''):
+        # Django's password view only checks has_change_permission(), so a
+        # subordinate check has to happen before anything else.
+        user = self.get_object(request, unquote(id))
+
+        if user is not None and user.is_superuser and not request.user.is_superuser:
+            raise PermissionDenied
+        return super().user_change_password(request, id, form_url)
+
     def save_model(self, request, obj, form, change):
         if not change:
             # By default set the staff flag to True
diff --git a/cms/cache/page.py b/cms/cache/page.py
index 1e67e215e..67d725f6f 100644
--- a/cms/cache/page.py
+++ b/cms/cache/page.py
@@ -19,10 +19,15 @@ from cms.utils.helpers import get_timezone_name
 from cms.utils.i18n import get_default_language_for_site
 
 
-def _page_cache_key(request):
+def _page_cache_key(request, vary_on=None):
     """
     Generate a cache key based on the request path and language.
     The language is determined following django-cms's language resolution order.
+
+    ``vary_on`` is an optional iterable of header names declared by plugins via
+    ``get_vary_cache_on()``. The request's values for those headers
+    are folded into the key so that responses varying on those headers are
+    cached separately per value.
     """
     if hasattr(request, "LANGUAGE_CODE"):
         language = request.LANGUAGE_CODE
@@ -37,9 +42,31 @@ def _page_cache_key(request):
     )
     if settings.USE_TZ:
         cache_key += ".%s" % get_timezone_name()
+    cache_key += ".%s" % _vary_on_hash(request, vary_on or [])
     return cache_key
 
 
+def _vary_on_hash(request, vary_on):
+    """Hash of the request's values for the given (plugin-declared) headers."""
+    ctx = hashlib.sha1()
+    for header in sorted(header.lower() for header in vary_on):
+        # Mirror Django's translation of header names to ``request.META`` keys.
+        meta_key = "HTTP_" + header.upper().replace("-", "_")
+        value = request.META.get(meta_key, "")
+        ctx.update(("%s=%s&" % (header, iri_to_uri(value))).encode("utf-8"))
+    return ctx.hexdigest()
+
+
+def _page_vary_headers_cache_key(request):
+    """Key under which the list of plugin-declared vary headers is stored.
+
+    The list cannot be known on a cache read until the page is rendered, so it
+    is persisted on write and looked up first on read (mirroring Django's
+    ``learn_cache_key`` / ``get_cache_key`` two-step approach).
+    """
+    return _page_cache_key(request) + ".vary-on"
+
+
 def set_page_cache(response):
     from django.core.cache import cache
 
@@ -80,16 +107,25 @@ def set_page_cache(response):
 
         if ttl > 0:
             # Adds expiration, etc. to headers
+            vary_on = sorted(vary_cache_on_set)
             patch_response_headers(response, cache_timeout=ttl)
-            patch_vary_headers(response, sorted(vary_cache_on_set))
+            patch_vary_headers(response, vary_on)
 
             version = _get_cache_version()
             # We also store the absolute expiration timestamp to avoid
             # recomputing it on cache-reads.
             expires_datetime = timestamp + timedelta(seconds=ttl)
             response_headers = get_response_headers(response)
+            # Persist the list of plugin-declared vary headers so the read path
+            # can rebuild the same (header-value aware) content key.
+            cache.set(
+                _page_vary_headers_cache_key(request),
+                vary_on,
+                ttl,
+                version=version,
+            )
             cache.set(
-                _page_cache_key(request),
+                _page_cache_key(request, vary_on),
                 (
                     response.content,
                     response_headers,
@@ -106,7 +142,11 @@ def set_page_cache(response):
 def get_page_cache(request):
     from django.core.cache import cache
 
-    return cache.get(_page_cache_key(request), version=_get_cache_version())
+    version = _get_cache_version()
+    # First resolve which headers (if any) the cached page varies on, then
+    # build the content key from this request's values for those headers.
+    vary_on = cache.get(_page_vary_headers_cache_key(request), version=version)
+    return cache.get(_page_cache_key(request, vary_on), version=version)
 
 
 def get_xframe_cache(page):
diff --git a/cms/forms/validators.py b/cms/forms/validators.py
index 1718997fd..bd9f1aa75 100644
--- a/cms/forms/validators.py
+++ b/cms/forms/validators.py
@@ -1,6 +1,7 @@
 from __future__ import annotations
 
 from typing import TYPE_CHECKING
+from urllib.parse import urlsplit
 
 from django.core.exceptions import ValidationError
 from django.core.validators import RegexValidator, URLValidator
@@ -8,7 +9,7 @@ from django.utils.html import escape
 from django.utils.safestring import mark_safe
 from django.utils.translation import gettext
 
-from cms.utils.urlutils import admin_reverse, relative_url_regex
+from cms.utils.urlutils import admin_reverse, path_segment_regex, relative_url_regex
 
 if TYPE_CHECKING:
     # Only needed for type hinting - avoid circular import
@@ -20,12 +21,58 @@ def validate_relative_url(value):
 
 
 def validate_url(value):
+    if "<" in value or ">" in value:
+        # ``relative_url_regex`` excludes angle brackets, but the absolute fallback below
+        # is Django's ``URLValidator``, whose path pattern accepts them as long as the
+        # value carries no space (``https://example.com/<script>alert(1)</script>``).
+        # Reject them before either branch runs, so markup cannot enter through a scheme.
+        raise ValidationError(
+            gettext("Enter a valid relative or absolute URL."),
+            code="invalid",
+        )
+
     try:
         # Validate relative urls first
         validate_relative_url(value)
     except ValidationError:
         # Fallback to absolute urls
         URLValidator()(value)
+    else:
+        # ``relative_url_regex`` only constrains the *characters* of a relative
+        # path, not the part before the first slash. Values such as
+        # ``javascript:alert(1)/x``, ``data:text/html,...`` or ``vbscript:.../x``
+        # therefore match the relative branch while still carrying a scheme that
+        # executes script when the value is later rendered into an ``href``
+        # (CWE-79). A genuine relative URL has no scheme, so reject any value
+        # that does. (Off-site targets such as ``https://example.com`` or
+        # ``//example.com`` are intentionally permitted -- this field allows
+        # absolute redirects -- and navigate rather than execute script.)
+        if urlsplit(value).scheme:
+            raise ValidationError(
+                gettext("Enter a valid relative or absolute URL."),
+                code="invalid",
+            )
+
+
+def validate_path_segment(value):
+    """Validate a single path segment, i.e. a path that contains no "/"."""
+    RegexValidator(
+        regex=path_segment_regex,
+        message=gettext("Enter a valid relative or absolute URL."),
+        code="invalid",
+    )(value)
+
+
+def validate_path(value):
+    """Validate a page path.
+
+    Unlike :func:`validate_url` this also accepts a single path segment such as ``contact``,
+    which ``relative_url_regex`` -- and therefore :func:`validate_url` -- never matches.
+    """
+    if "/" in value:
+        validate_url(value)
+    else:
+        validate_path_segment(value)
 
 
 def validate_url_uniqueness(
@@ -34,8 +81,9 @@ def validate_url_uniqueness(
     """Checks for conflicting urls"""
     from cms.models.pagemodel import Page, PageUrl
 
-    if "/" in path:
-        validate_url(path)
+    # Single-segment paths used to skip validation entirely, so an "Overwrite URL" without a
+    # "/" could hold arbitrary characters.
+    validate_path(path)
 
     path = path.strip("/")
     page_urls = PageUrl.objects.get_for_site(site, language=language).filter(path=path)
diff --git a/cms/forms/wizards.py b/cms/forms/wizards.py
index 4d9382a50..9f350dcfd 100644
--- a/cms/forms/wizards.py
+++ b/cms/forms/wizards.py
@@ -115,6 +115,8 @@ class CreateCMSPageForm(AddPageForm):
             parent_page = None
 
         if parent_page:
+            if parent_page.site_id != self._site.pk:
+                raise ValidationError("Site doesn't match the parent's page site")
             has_perm = user_can_add_subpage(self._user, target=parent_page)
         else:
             has_perm = user_can_add_page(self._user)
diff --git a/cms/models/contentmodels.py b/cms/models/contentmodels.py
index 6a1a69d4d..293c238bd 100644
--- a/cms/models/contentmodels.py
+++ b/cms/models/contentmodels.py
@@ -192,6 +192,9 @@ class PageContent(models.Model):
     def has_placeholder_change_permission(self, user):
         return self.page.has_change_permission(user)
 
+    def has_placeholder_view_permission(self, user):
+        return self.page.has_view_permission(user)
+
     def has_publish_permission(self, user):
         return self.page.has_publish_permission(user)
 
diff --git a/cms/models/pagemodel.py b/cms/models/pagemodel.py
index 951ade6a2..fad0b8334 100644
--- a/cms/models/pagemodel.py
+++ b/cms/models/pagemodel.py
@@ -398,7 +398,7 @@ class Page(MP_Node):
         else:
             self.parent.add_sibling(pos=position, instance=self)
 
-    def move_page(self, target_page, position="first-child"):
+    def move_page(self, target_page, position="first-child", user=None):
         """
         Called from admin interface when page is moved. Should be used on
         all the places which are changing page position. Used like an interface
@@ -407,6 +407,10 @@ class Page(MP_Node):
         assert isinstance(target_page, Page), f"{target_page} is not an instance of Page."
         inherited_template = self.template == constants.TEMPLATE_INHERITANCE_MAGIC
 
+        # Snapshot before the move: the ancestors protecting this subtree stop
+        # doing so as soon as its path changes.
+        inherited_restrictions = self.get_view_restrictions(inherited_only=True)
+
         if inherited_template and target_page.is_root() and position in ("left", "right"):
             # The page is being moved to a root position.
             # Explicitly set the inherited template on the titles
@@ -430,6 +434,10 @@ class Page(MP_Node):
         self.update(parent=self.parent)
         self.refresh_from_db(fields=("path", "depth"))
 
+        # The subtree left the ancestors it inherited its view restrictions
+        # from, so they have to be materialized on its new root.
+        self.apply_view_restrictions(inherited_restrictions, user=user)
+
         # Update the urls for the page being moved and its descendants.
         _lock_tree_roots(self)
 
@@ -451,6 +459,85 @@ class Page(MP_Node):
         models.query.QuerySet.delete(plugins)
         return placeholders
 
+    def get_view_restrictions(self, inherited_only=False):
+        """Snapshot the ``can_view`` grants that currently protect this page.
+
+        Each entry is a ``(user_id, group_id, grant_on)`` tuple whose scope is
+        expressed relative to *this* page: a grant inherited from an ancestor
+        becomes ``ACCESS_PAGE_AND_DESCENDANTS`` when it also covers what is
+        below this page, and ``ACCESS_PAGE`` when it stops here. The page's own
+        rows keep their own scope.
+        """
+        from cms.models import ACCESS_PAGE, ACCESS_PAGE_AND_DESCENDANTS, PagePermission
+        from cms.models.permissionmodels import MASK_DESCENDANTS
+
+        if not get_cms_setting("PERMISSION"):
+            return []
+
+        restrictions = [
+            (
+                permission.user_id,
+                permission.group_id,
+                ACCESS_PAGE_AND_DESCENDANTS if permission.grant_on & MASK_DESCENDANTS else ACCESS_PAGE,
+            )
+            for permission in PagePermission.objects.for_page(self).filter(can_view=True)
+            if permission.page_id != self.pk
+        ]
+
+        if not inherited_only:
+            restrictions += [
+                (permission.user_id, permission.group_id, permission.grant_on)
+                for permission in self.pagepermission_set.filter(can_view=True)
+            ]
+        return restrictions
+
+    def apply_view_restrictions(self, restrictions, user=None):
+        """Recreate ``restrictions`` (from ``get_view_restrictions``) on this page.
+
+        Used when a page leaves the subtree its view restrictions came from: the
+        ancestors that protected it no longer do, so their grants have to be
+        materialized here. Only ``can_view`` is carried over -- the editing
+        privileges attached to the original rows are not privileges of the new
+        location. Grants the page already inherits at its new position with at
+        least the same scope are skipped, so repeated moves do not pile up
+        redundant rows.
+        """
+        from cms.cache.permissions import clear_permission_cache
+        from cms.models import PagePermission
+        from cms.models.permissionmodels import MASK_DESCENDANTS
+        from cms.utils.permissions import clear_permission_lru_caches
+
+        if not restrictions or not get_cms_setting("PERMISSION"):
+            return []
+
+        def scope(grant_on):
+            return 2 if grant_on & MASK_DESCENDANTS else 1
+
+        covered = {}
+        for permission in PagePermission.objects.for_page(self).filter(can_view=True):
+            audience = (permission.user_id, permission.group_id)
+            covered[audience] = max(covered.get(audience, 0), scope(permission.grant_on))
+
+        new_permissions = [
+            PagePermission(
+                page=self,
+                user_id=user_id,
+                group_id=group_id,
+                grant_on=grant_on,
+                **{flag: flag == "can_view" for flag in PagePermission.get_all_permissions()},
+            )
+            for user_id, group_id, grant_on in restrictions
+            if scope(grant_on) > covered.get((user_id, group_id), 0)
+        ]
+
+        if new_permissions:
+            PagePermission.objects.bulk_create(new_permissions)
+            # bulk_create does not emit the permission signals.
+            clear_permission_cache()
+            if user is not None:
+                clear_permission_lru_caches(user)
+        return new_permissions
+
     def copy(
         self,
         site,
@@ -544,7 +631,13 @@ class Page(MP_Node):
                 permissions_new.append(permission)
 
             if permissions_new:
+                from cms.cache.permissions import clear_permission_cache
+                from cms.utils.permissions import clear_permission_lru_caches
+
                 new_page.pagepermission_set.bulk_create(permissions_new)
+                # bulk_create does not emit the permission signals.
+                clear_permission_cache()
+                clear_permission_lru_caches(user)
         return new_page
 
     def copy_with_descendants(
@@ -581,7 +674,10 @@ class Page(MP_Node):
                 Prefetch("pagecontent_set", queryset=PageContent.admin_manager.all()),
             )
         )
-        new_root_page = self.copy(target_site, parent_page=parent_page, user=user)
+        if copy_permissions:
+            # Snapshot paths before inserting the copy can move source nodes.
+            inherited_restrictions = self.get_view_restrictions(inherited_only=True)
+        new_root_page = self.copy(target_site, parent_page=parent_page, permissions=copy_permissions, user=user)
 
         if target_page and position in ("first-child"):
             # target page is a parent and user has requested to
@@ -600,6 +696,10 @@ class Page(MP_Node):
             pages_by_id[page.id] = page.copy(
                 target_site, parent_page=parent, translations=True, permissions=copy_permissions, user=user
             )
+
+        if copy_permissions:
+            # Ancestors outside the copied subtree will no longer protect it.
+            new_root_page.apply_view_restrictions(inherited_restrictions, user=user)
         return new_root_page
 
     def delete(self, *args, **kwargs):
diff --git a/cms/models/settingmodels.py b/cms/models/settingmodels.py
index e27418a86..3f0857f28 100644
--- a/cms/models/settingmodels.py
+++ b/cms/models/settingmodels.py
@@ -5,9 +5,13 @@ from django.utils.translation import gettext_lazy as _
 
 
 class PlaceholderForeignKey(models.ForeignKey):
-    def run_checks(self, *args, **kwargs):
-        # User always has permission to change their own clipboard
-        return True
+    def run_checks(self, placeholder, user):
+        # A clipboard is private to its owner: only they have permission to
+        # change it. Other users must not be able to read from or write to it.
+        try:
+            return placeholder.source.has_placeholder_change_permission(user)
+        except AttributeError:
+            return False
 
 
 class UserSettings(models.Model):
@@ -36,5 +40,7 @@ class UserSettings(models.Model):
         return force_str(self.user)
 
     def has_placeholder_change_permission(self, user):
-        # User always has permission to change their own clipboard
-        return True
+        # User always has permission to change their own clipboard, but only
+        # their own: a clipboard may contain content other users are not
+        # allowed to see.
+        return self.user_id == user.pk or user.is_superuser
diff --git a/cms/utils/page_permissions.py b/cms/utils/page_permissions.py
index dd245ae6b..38c9dc139 100644
--- a/cms/utils/page_permissions.py
+++ b/cms/utils/page_permissions.py
@@ -42,7 +42,7 @@ def _get_all_placeholders(page, language=None):
     page_contents = PageContent.admin_manager.filter(page=page)
     if language:
         page_contents = page_contents.filter(language=language)
-    content_type = ContentType.objects.get_for_model(Placeholder)
+    content_type = ContentType.objects.get_for_model(PageContent)
     return Placeholder.objects.filter(
         content_type=content_type,
         object_id__in=page_contents.values_list('pk', flat=True)
@@ -176,7 +176,7 @@ def user_can_delete_page(user, page, site=None):
 
     placeholders = _get_all_placeholders(page)
     for placeholder in placeholders:
-        if not placeholder.has_delete_plugins_permission(user, [placeholders.source.language]):
+        if not placeholder.has_delete_plugins_permission(user, [placeholder.source.language]):
             return False
     return True
 
@@ -284,7 +284,7 @@ def user_can_view_page(user, page, site=None):
         # Page has no restrictions but user can't see unrestricted pages
         return False
 
-    if user_can_change_page(user, page):
+    if user_can_change_page(user, page, site=site):
         # If user has change permissions on a page
         # then he can automatically view it.
         return True
@@ -293,6 +293,7 @@ def user_can_view_page(user, page, site=None):
         page=page,
         user=user,
         action='view_page',
+        site=site,
         check_global=False,
     )
     return has_perm
@@ -369,6 +370,59 @@ def _perm_tuples_to_ids(perm_tuples):
     return list(Page.objects.filter(allowed_pages).values_list('pk', flat=True))
 
 
+def user_can_relocate_descendants(user, page, site, parent_page, keep_restrictions=True):
+    """Allow unreadable descendants only when they stay unreadable at ``parent_page``.
+
+    The caller checks root view access and destination add access separately.
+    ``copy_with_descendants`` and ``Page.move_page`` preserve inherited source
+    view restrictions. Destination grants can nevertheless widen access: change
+    permission also confers view access, even on a restricted page.
+    """
+    unreadable = [
+        descendant for descendant in page.get_descendant_pages()
+        if not user_can_view_page(user, descendant, page.site)
+    ]
+    if not unreadable:
+        return True
+    if not keep_restrictions:
+        return False
+
+    # Fetch destination permissions without reusing source-site permission caches.
+    view_permissions = get_view_perm_tuples(user, site, use_cache=False)
+    change_permissions = (
+        get_change_perm_tuples(user, site, use_cache=False)
+        if user.has_perm(PAGE_CHANGE_CODENAME) else []
+    )
+    if GRANT_ALL_PERMISSIONS in (view_permissions, change_permissions):
+        return False
+
+    # An all-zero segment cannot identify an existing page. Only permissions
+    # inherited from the destination ancestors can match these prospective paths.
+    root_path = (parent_page.path if parent_page else '') + '0' * Page.steplen
+    destination_permissions = [PermissionTuple(perm) for perm in (*view_permissions, *change_permissions)]
+    return not any(
+        permission.contains(root_path + descendant.path[len(page.path):])
+        for descendant in unreadable
+        for permission in destination_permissions
+    )
+
+
+def user_can_copy_descendants(user, page, site, parent_page, copy_permissions):
+    """Whether ``page`` may be copied below ``parent_page`` with its descendants."""
+    return user_can_relocate_descendants(
+        user, page, site, parent_page, keep_restrictions=copy_permissions
+    )
+
+
+def user_can_move_descendants(user, page, site, parent_page):
+    """Whether ``page`` may be moved below ``parent_page`` with its descendants.
+
+    A move always preserves the subtree's view restrictions, so only the
+    destination's own grants can widen access.
+    """
+    return user_can_relocate_descendants(user, page, site, parent_page)
+
+
 def get_add_perm_tuples(user, site, check_global=True, use_cache=True):
     """
     Give a list of page where the user has add page rights or the string
diff --git a/cms/utils/permissions.py b/cms/utils/permissions.py
index ec4bd660c..4482d6c7d 100644
--- a/cms/utils/permissions.py
+++ b/cms/utils/permissions.py
@@ -58,6 +58,28 @@ def get_model_permission_codename(model, action):
     return opts.app_label + '.' + get_permission_codename(action, opts)
 
 
+def user_can_view_placeholder_source(user, source):
+    """Whether ``user`` may view the placeholders attached to ``source``.
+
+    Viewing the (read-only) structure board of a frontend-editable object
+    requires only *view* permission; mutating its plugins stays gated by
+    change permission at the plugin endpoints. This lets headless reviewers
+    inspect content structure without edit rights.
+
+    Honours a custom ``has_placeholder_view_permission`` hook on the object
+    and otherwise grants access to users holding the model/object ``view`` or
+    ``change`` permission (change implies the right to view).
+    """
+    if hasattr(source, "has_placeholder_view_permission"):
+        return source.has_placeholder_view_permission(user)
+    model = type(source)
+    perms = (
+        get_model_permission_codename(model, "view"),
+        get_model_permission_codename(model, "change"),
+    )
+    return any(user.has_perm(perm) or user.has_perm(perm, source) for perm in perms)
+
+
 def _has_global_permission(user, site, action):
     if not user.is_authenticated:
         return False
@@ -82,6 +104,103 @@ def _has_global_permission(user, site, action):
     return has_perm
 
 
+def _global_permission_flags(queryset):
+    """OR together the ``can_*`` flags of every row in ``queryset``."""
+    flags = GlobalPagePermission.get_all_permissions()
+    granted = set()
+
+    for row in queryset.values(*flags):
+        granted.update(flag for flag in flags if row[flag])
+    return granted
+
+
+def _managed_global_permission_flags(queryset):
+    """Like :func:`_global_permission_flags`, but empty without ``can_change_permissions``.
+
+    Holding a flag on a site is not enough to hand it out there: the user must
+    also be allowed to manage permissions on that site.
+    """
+    granted = _global_permission_flags(queryset)
+    return granted if "can_change_permissions" in granted else set()
+
+
+def get_grantable_global_permissions(user, site_ids=None):
+    """Return the ``can_*`` flags ``user`` may hand out through a global permission.
+
+    A delegated permission manager must never grant a right they do not hold
+    themselves (see ``docs/explanation/permissions.rst``), so what is grantable
+    depends on the sites the grant would cover:
+
+    * ``site_ids=None`` -- the union of the flags the user holds on any site.
+      The widest set they could ever grant, used to decide which fields to
+      offer at all.
+    * ``site_ids=[]`` -- an empty ``GlobalPagePermission.sites`` means "every
+      site", so granting requires an equally unrestricted grant of the flag.
+    * a non-empty list -- the flags held on *every* one of those sites. A flag
+      held on one site alone cannot be used to grant it on another.
+
+    For ``[]`` and a list of sites, nothing is grantable on a site where the user
+    lacks ``can_change_permissions``, so ``"can_change_permissions" in result``
+    tells whether the user may manage permissions on all of those sites.
+
+    In every case a flag is only grantable if the user also holds the Django
+    model permissions that page actions require alongside it.
+    """
+    all_flags = set(GlobalPagePermission.get_all_permissions())
+
+    if not user or not user.is_authenticated:
+        return set()
+
+    if user.is_superuser or not get_cms_setting('PERMISSION'):
+        return all_flags
+
+    if site_ids is None:
+        held = _global_permission_flags(GlobalPagePermission.objects.with_user(user))
+    elif not site_ids:
+        held = _managed_global_permission_flags(
+            GlobalPagePermission.objects.with_user(user).filter(sites__isnull=True)
+        )
+    else:
+        held = all_flags
+        for site_id in site_ids:
+            held &= _managed_global_permission_flags(
+                GlobalPagePermission.objects.get_with_site(user, site_id)
+            )
+            if not held:
+                break
+    return held & _flags_with_django_permissions(user)
+
+
+# ``can_view`` has no Django permission counterpart: viewing restricted pages
+# is governed by CMS permissions alone.
+_global_permission_actions = {
+    "can_add": "add_page",
+    "can_change": "change_page",
+    "can_delete": "delete_page",
+    "can_publish": "publish_page",
+    "can_change_advanced_settings": "change_page_advanced_settings",
+    "can_change_permissions": "change_page_permissions",
+    "can_move_page": "move_page",
+}
+
+
+def _flags_with_django_permissions(user):
+    """Return the ``can_*`` flags whose Django model permissions ``user`` holds.
+
+    A CMS flag alone does not let a user act: the page permission checks also
+    require the corresponding Django permissions (``auth_permission_required``).
+    A manager holding the flag but not the Django permission does not have the
+    right, so they must not be able to hand it out either.
+    """
+    from cms.utils.page_permissions import _django_permissions_by_action
+
+    return {
+        flag for flag in GlobalPagePermission.get_all_permissions()
+        if flag not in _global_permission_actions
+        or user.has_perms(_django_permissions_by_action[_global_permission_actions[flag]])
+    }
+
+
 def user_can_add_global_permissions(user, site):
     return _has_global_permission(user, site, action='add')
 
@@ -251,6 +370,10 @@ def get_subordinate_users(user, site):
     If user haves global permissions or is a superuser, then he can see all the
     users.
 
+    Superusers are never subordinate to a non-superuser, no matter how many
+    permissions the latter holds. Otherwise a delegated administrator could
+    manage - and take over - a superuser account.
+
     This function is currently used in PagePermissionInlineAdminForm for limit
     users in permission combobox.
 
@@ -269,6 +392,13 @@ def get_subordinate_users(user, site):
     """
     from cms.utils.page_permissions import get_change_permissions_perm_tuples
 
+    def without_superusers(qs):
+        # A non-superuser must never be handed a superuser as a subordinate:
+        # being able to manage the account means being able to take it over.
+        if user.is_superuser:
+            return qs
+        return qs.exclude(is_superuser=True)
+
     try:
         user_level = get_user_permission_level(user, site)
     except NoPermissionsException:
@@ -279,10 +409,10 @@ def get_subordinate_users(user, site):
             Q(is_staff=True) & Q(pageuser__created_by=user) & Q(pagepermission__page=None)
         )
         qs = qs.exclude(pk=user.pk).exclude(groups__user__pk=user.pk)
-        return qs
+        return without_superusers(qs)
 
     if user_level == ROOT_USER_LEVEL:
-        return get_user_model().objects.all()
+        return without_superusers(get_user_model().objects.all())
 
     from cms.models import PermissionTuple
     allow_list = Q()
@@ -298,7 +428,7 @@ def get_subordinate_users(user, site):
         )
     )
     qs = qs.exclude(pk=user.pk).exclude(groups__user__pk=user.pk)
-    return qs
+    return without_superusers(qs)
 
 
 def get_subordinate_groups(user, site):
diff --git a/cms/utils/urlutils.py b/cms/utils/urlutils.py
index ecb1710a1..484d396fd 100644
--- a/cms/utils/urlutils.py
+++ b/cms/utils/urlutils.py
@@ -22,7 +22,16 @@ any_path_re = re.compile('^/?[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)*/?$')
 # /test/
 # ./test/
 # ../test/
-relative_url_regex = re.compile(r'^[^/<>]+/[^/<>].*$|^/[^/<>]*.*$', re.IGNORECASE)
+# ``<`` and ``>`` are excluded over the *whole* value, not just the leading segment: a
+# trailing ``.*`` used to let markup through as soon as one safe character preceded it
+# (e.g. ``foo/a<img src=x onerror=alert(1)>``).
+relative_url_regex = re.compile(r'^[^/<>]+/[^/<>][^<>]*$|^/[^<>]*$', re.IGNORECASE)
+
+# checks validity of a single path segment, e.g. an "Overwrite URL" of "contact".
+# ``relative_url_regex`` only matches values containing a "/", so slug-like paths need
+# their own check. The character class mirrors the one above; the empty path is allowed
+# because that is the home page.
+path_segment_regex = re.compile(r'^[^/<>]*$', re.IGNORECASE)
 
 
 def levelize_path(path):
diff --git a/cms/views.py b/cms/views.py
index f9d0b5fa1..e1ed90b1c 100644
--- a/cms/views.py
+++ b/cms/views.py
@@ -47,6 +47,8 @@ from cms.utils.i18n import (
     is_language_prefix_patterns_used,
 )
 from cms.utils.page import get_page_from_request
+from cms.utils.page_permissions import user_can_view_page
+from cms.utils.permissions import user_can_view_placeholder_source
 from cms.utils.placeholder import get_declared_placeholders_for_obj, get_placeholder_conf
 
 
@@ -255,8 +257,19 @@ def render_object_structure(request, content_type_id, object_id):
         if issubclass(content_type.model_class(), PageContent):
             content_type_obj = PageContent._base_manager.select_related("page").get(pk=object_id)
             request.current_page = content_type_obj.page
+            # Enforce the same page-view permission as the edit and preview
+            # endpoints (which check it via render_page()). Without this, a
+            # staff user who cannot view a restricted page could still read its
+            # plugin structure through this endpoint.
+            if not user_can_view_page(request.user, content_type_obj.page):
+                raise Http404
         else:
             content_type_obj = content_type.get_object_for_this_type(pk=object_id)
+            # Viewing the structure board requires only view permission (as the
+            # page branch above does via user_can_view_page). Mutations remain
+            # gated by change permission at the plugin endpoints.
+            if not user_can_view_placeholder_source(request.user, content_type_obj):
+                raise Http404
     except ObjectDoesNotExist as err:
         raise Http404 from err
 
@@ -316,6 +329,13 @@ def render_object_endpoint(request, content_type_id, object_id, require_editable
                     return _handle_no_apphook(request)
         else:
             content_type_obj = content_type.get_object_for_this_type(pk=object_id)
+            # Enforce the same object-level view check as the structure endpoint
+            # (and, for the page branch above, render_page()'s user_can_view_page).
+            # Without this, any staff user could read the rendered plugin content
+            # of any frontend-editable object. Mutations remain gated by change
+            # permission at the plugin endpoints.
+            if not user_can_view_placeholder_source(request.user, content_type_obj):
+                raise Http404
     except ObjectDoesNotExist as err:
         raise Http404 from err
 
diff --git a/cms/wizards/forms.py b/cms/wizards/forms.py
index 2f0c73315..0ab533c2f 100755
--- a/cms/wizards/forms.py
+++ b/cms/wizards/forms.py
@@ -74,6 +74,7 @@ class WizardStep1Form(BaseFormMixin, forms.Form):
 
     def __init__(self, *args, **kwargs):
         super().__init__(*args, **kwargs)
+        self.fields['page'].queryset = Page.objects.on_site(self._site)
         # set the entries here to get an up to date list of entries.
         self.fields['entry'].choices = entry_choices(
             user=self._request.user,
diff --git a/cms/wizards/views.py b/cms/wizards/views.py
index ec11839ca..8ef6d06c2 100644
--- a/cms/wizards/views.py
+++ b/cms/wizards/views.py
@@ -87,7 +87,7 @@ class WizardCreateView(SessionWizardView):
         else:
             page_pk = self.page_pk or self.request.GET.get('page', None)
             if page_pk and page_pk != 'None':
-                kwargs['wizard_page'] = Page.objects.filter(pk=page_pk).first()
+                kwargs['wizard_page'] = Page.objects.filter(pk=page_pk, site=self.site).first()
             else:
                 kwargs['wizard_page'] = None
             kwargs['wizard_language'] = get_site_language_from_request(
CYBERSWEEP_FULL_FIX_EOF
