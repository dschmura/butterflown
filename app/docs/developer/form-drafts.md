---
title: Form drafts
description: Opt-in, client-side recovery for long forms — encrypted snapshots saved to localStorage, expired after 48 hours — and what stays put when a page refreshes itself
keywords: form drafts client-side recovery localStorage encryption draft recovery refresh morph open menu dialog state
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
- On a form that starts empty and has choices to make, such as a role, mark every field that holds what someone writes with `data-form-draft-content`. A draft is then kept only while one of them has something in it. Mark all of them: words in a field without the mark don't count, and are not kept on their own. Without any mark, every change to the form keeps a draft.
- Keep a draft to the tab with `data-form-draft-storage-value="session"`. It goes into `sessionStorage` instead of `localStorage`, under a key derived from the current sign-in (`FormDraftKey.for_session`: the session id and the server's secret, delivered as `form-draft-session-key` and `form-draft-session-scope`).
  - Tab-only, and unreadable after you sign out, but not protected from code running on the page: the key ships in it.
  - It ends when the tab closes.
  - It's swept on sign-out, and on any page that loads with no session or a different one (`app/javascript/form_draft_sign_out.js`). So signing out in one tab clears it in the others the next time they load.
  - The memory and reflection forms use it, since what a member writes there is the most personal thing in the app.
  - Drafts in `localStorage` keep the per-user key.
- **Signing out clears every draft on the device**, in `localStorage` and `sessionStorage` alike, when the sign-out form is submitted (`app/javascript/form_draft_sign_out.js`). A session that merely expires leaves device drafts for the next sign-in, under the same per-user key.
- Override expiry per form: `data-form-draft-expires-in-hours-value="24"` (hours, default 48).

## While a draft is on offer

An earlier draft stays as it is until the person picks **Recover** or **Discard**, even if they start typing first. Until they pick, what they type is not backed up.

- **Recover** puts the draft back in the form, over anything typed in the same fields.
- **Discard** deletes the draft and starts backing up what they typed meanwhile.
- **Sending the form** deletes the draft. If the server refuses the form, the draft stays on offer.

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

## Refreshes while someone types

A change by one member refreshes every open page in the workspace. From the first change to a form until it's sent, `app/javascript/unsaved_forms.js` keeps that form as it is, with any field outside it that joins it by `form=`, and lets the rest of the page update. This covers every form, with or without a draft, including the rich text editor and pickers, and needs no markup.

- **After it's sent,** the form takes the server's answer again. If the request never reached the server, the words stay.
- **Until then,** the form doesn't show changes someone else saves to the same record, and the last save wins.
- **In your own controller,** `hasUnsavedChanges(form)` from `unsaved_forms` says whether a form is being kept. Setting a field from JavaScript counts only if you dispatch `input` or `change` on it.

## Refreshes while something is open

Apart from a form being filled in, the same refresh sets the page back to what the server sent. Anything the browser changed on its own is lost unless its controller keeps it.

- **A dialog stays open,** with the focus inside it, if its `id` is the same on every render, such as `id: dom_id(record, :remove)`. Without one the partial makes up a new `id` each time, and a refresh swaps the open dialog for a closed one. After a form in it saves and redirects, the dialog closes.
- **A menu closes,** and one click opens it again. So does a fold made with `<details>`.
- **In your own controller,** the element stays connected through a refresh, so `connect()` doesn't run again. If it writes text or attributes that must not go back, write them again on `turbo:morph-element`, as `confirm_input_controller.js` does. Decide whether something is open by looking at the page, not at a field of the controller, or the two can disagree after a refresh.

## Security posture

Encryption protects drafts at rest on the device; it does not protect a live session from XSS — CSP and output escaping do.

Drafts are AES-256-GCM-encrypted per user (key derived server-side, delivered via meta tag, imported once and scrubbed from the DOM). A different user on the same browser cannot read them, and their entries are swept on the next user's first draft-enabled page view. Rotating `secret_key_base` invalidates outstanding drafts. Concurrent tabs are last-write-wins. If you add session-replay or DOM-capturing telemetry, scrub the `form-draft-key` before sending. If a form needs drafts with real retention guarantees, use server-side autosave instead — this feature is deliberately not that.

## Expiry and cleanup

Drafts expire after 48 hours, or sooner when kept to the tab (see the storage value above). The stored entry is deleted on **Discard**, on a successful submit, on sign-out, or when a read finds it expired or invalid — **Recover** fills the form but leaves the entry in place until one of those events (or the next autosave overwrites it). Pending edits are flushed to storage on Turbo navigation (`turbo:before-visit`) and when the tab is hidden (`visibilitychange`); recovery itself is offered only on the next page render.
