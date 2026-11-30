---
title: Form drafts
description: Opt-in, client-side recovery for long forms — encrypted snapshots saved to localStorage, expired after 48 hours
keywords: form drafts client-side recovery localStorage encryption draft recovery
---

# Form drafts

Opt-in, client-side draft recovery for long forms. As the user types, an encrypted snapshot of the form is saved to the browser's localStorage; on return, a notice offers **Recover** / **Discard**. Drafts expire after 48 hours and never leave the browser.

## Opting a form in

```erb
<%= form_with model: @thing, id: "thing_form", data: {
      controller: "form-draft",
      action: "input->form-draft#save change->form-draft#save turbo:submit-end->form-draft#submitEnd"
    } do |form| %>
  <%= render "shared/form_draft_notice" %>
  ...fields...
<% end %>
```

**Key requirements:**

- **Form must have an `id`** — `form_with` does not auto-id the form element; the default draft key falls back to `action:method`. Assign an explicit `id:` so drafts are keyed consistently.
- Repeated identical forms on one page must set `data-form-draft-key-value` (e.g., `dom_id(record, :draft)`) to avoid collisions.
- Exclude any field with `data-form-draft-ignore`, or every field inside an element carrying it. Passwords are always excluded, regardless.
- Keep a draft to the tab with `data-form-draft-storage-value="session"`. It goes into `sessionStorage` instead of `localStorage`, under a key derived from the current sign-in (`FormDraftKey.for_session`: the session id and the server's secret, delivered as `form-draft-session-key` and `form-draft-session-scope`).
  - Tab-only, and unreadable after you sign out, but not protected from code running on the page: the key ships in it.
  - It ends when the tab closes.
  - It's swept on sign-out, and on any page that loads with no session or a different one (`app/javascript/form_draft_sign_out.js`). So signing out in one tab clears it in the others the next time they load.
  - The memory and reflection forms use it, since what a member writes there is the most personal thing in the app.
  - Drafts in `localStorage` keep the per-user key.
- **Signing out clears every draft on the device**, in `localStorage` and `sessionStorage` alike, when the sign-out form is submitted (`app/javascript/form_draft_sign_out.js`). A session that merely expires leaves device drafts for the next sign-in, under the same per-user key.
- Override expiry per form: `data-form-draft-expires-in-hours-value="24"` (hours, default 48).

## What NOT to attach it to

- **Auth forms** (sign-in, password change, passkeys) — never.
- **Auto-submit forms** — recovery dispatches `change`, which would trigger submission.
- **Hidden-backed widgets** — a widget whose value lives in a bare hidden input with no visible control cannot recover: `recover()` never writes hidden fields back, and the announcement degrades to "could not be restored". Draftable fields must be DOM descendants of the form (`form=`-attribute outsiders are excluded).

## Rich text (Lexxy)

Lexxy **does** recover, and needs one extra action. `<lexxy-editor>` is a form-associated custom element: it carries the `name`, it participates in `FormData`, and its `value` setter re-renders the editor — so the generic restore path already handles it. What it does not do is emit `input` or `change`, so add its own event:

```erb
data: {
  controller: "form-draft",
  action: "input->form-draft#save change->form-draft#save lexxy:change->form-draft#save turbo:submit-end->form-draft#submitEnd"
}
```

One thing to watch on a form with an editor:

- **Mark hidden routing fields `data-form-draft-ignore`.** A hidden field with no visible sibling (a `type` discriminator carried from the URL, say) downgrades every restore to the partial announcement — telling the user content was left behind when the editor was in fact refilled.

## Security posture

Encryption protects drafts at rest on the device; it does not protect a live session from XSS — CSP and output escaping do.

Drafts are AES-256-GCM-encrypted per user (key derived server-side, delivered via meta tag, imported once and scrubbed from the DOM). A different user on the same browser cannot read them, and their entries are swept on the next user's first draft-enabled page view. Rotating `secret_key_base` invalidates outstanding drafts. Concurrent tabs are last-write-wins. If you add session-replay or DOM-capturing telemetry, scrub the `form-draft-key` before sending. If a form needs drafts with real retention guarantees, use server-side autosave instead — this feature is deliberately not that.

## Expiry and cleanup

Drafts expire after 48 hours, or sooner when kept to the tab (see the storage value above). The stored entry is deleted on **Discard**, on a successful submit, on sign-out, or when a read finds it expired or invalid — **Recover** fills the form but leaves the entry in place until one of those events (or the next autosave overwrites it). Pending edits are flushed to storage on Turbo navigation (`turbo:before-visit`) and when the tab is hidden (`visibilitychange`); recovery itself is offered only on the next page render.
