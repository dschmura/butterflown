---
title: Joining a community
description: Inviting someone with a name and a note, the invitation page, signing up with the code of conduct, a new member's four joining steps (welcome, code of conduct, mentions, profile), the gate that holds them there, the community's welcome, and the code of conduct page with its version and contact
keywords: joining onboarding invitation invite note invitee_name code of conduct CodeOfConduct CodeOfConductAcceptance version OPERATOR_CONTACT welcome joining_step Membership::Joining arrived_year left_year approximate mention setting sign up registration
---

# Joining a community

How someone comes into a community: an admin invites them, they read the invitation, make an account or sign in, and take four short steps before they reach the feed. Admissions and invitations themselves are the template's; see [users and workspaces](/docs/developer/users-and-workspaces).

## Inviting someone

An admin's invitation form (`/workspaces/:slug/invitations/new`) asks for one person at a time: their name, their email, what they can do (the role) and an optional note.

- The name and note are kept with the invitation, encrypted (`Invitation#invitee_name`, `#note`), and cleared when it's accepted. The People screen shows the name on a pending invitation. Both are filtered from the logs.
- The note is shown on the invitation page, never in the email.
- **The email** opens with the community's invitation message: the admins' own words, set under Settings beside the welcome, or by default "Ana Rivera has invited you to join Lakeside School on Butterflown." It's plain text with two placeholders, `%{community}` and `%{inviter}` (the inviter's name, never their address), filled in one pass by `Workspace#invitation_message_for`; any other placeholder is refused by name, and it keeps to 1,000 characters. The accept, decline and don't-invite-me links and the expiry note always follow, and the admins can't change them. The subject is always "You've been invited to join a community on Butterflown.", which names no community. Settings previews the email with the admin as the inviter.
- An invitation lasts 14 days (`Invitation::LIFETIME`), and so does its don't-invite-me link.
- The form posts `invitation[emails]`, the template's field, so `Invitation.bulk_invite!` keeps every check it makes (blocks, duplicates, the cap). A missing address, or a name or note over its limit, comes back with an error summary; whether an address was already invited or blocked is never said.

## The invitation page

`/invitations/:token/accept` names the community, who invited them and their role, shows the note as plain text, and links to the code of conduct, which the invitee will agree to before joining. One primary link, "Continue with your email", leads to the email-first page, which makes the account or signs them in.

## The code of conduct

`/code-of-conduct` (`CodeOfConductsController`) shows the code to anyone, signed in or not, so an invitee can read it first. Its words are in `config/locales/en/code_of_conduct.en.yml`, rendered by `code_of_conducts/_text`, which the joining step renders too.

- **The version.** `CodeOfConduct::VERSION` names the wording; `TOOK_EFFECT_ON` is the date the page shows. Changing the words means a new version: every agreement on record keeps the version it was made under.
- **The contact.** The Contact section shows `OPERATOR_CONTACT`, an email address (linked with `mailto:`) or a web address (`http` or `https`). Anything else shows as words, never as a link. With nothing set, the page says a contact will be listed there. The address is never written into the code.
- **Agreements.** `CodeOfConductAcceptance` records who agreed, to which version, and where: at sign-up (no community) or on joining a community. They go with the account and with the community.
- **Links to it.** The sign-up form, the invitation page, the joining step, and the moderation screens (flagging, asking for removal, answering a request) link to the page.

## Signing up

The magic-link registration form has a tick box: "I agree to the Butterflown code of conduct", with the code linked above it. Without it no account is made and the link stays usable. The agreement is recorded in the same transaction that makes the account.

The tick box is a virtual `User#code_of_conduct` checked with `acceptance` on create, and on the `completing` context below.

**Google or GitHub.** `OauthLink` makes the account with `awaiting_completion: true`. Until it finishes "Complete your account" (`/account_completion`, `AccountCompletionsController`: first and last name prefilled from the provider, and the same tick box), `RequiresCompletedAccount` sends every HTML request there and answers anything else with 403; only the step, the code of conduct page and signing out skip it (`spec/code_smells/account_completion_is_required_spec.rb`). `User#complete_account` records the agreement with the account, outside any community, and they go on to the page they were heading for. Passkeys and passwords never make an account: a passkey is added to a signed-in account, and a password signs in an existing one. Accounts the operator makes, and every account made before this, are not asked. Each person still agrees again for each community when they join it.

## The joining steps

`Workspace#admit`, the one door for invitations and join links, starts a new member at the first step (`memberships.joining_step = "welcome"`). Someone coming back after leaving starts again, so they agree to the current code. An invitation to one of the template's projects inside the community, which admits an existing member without a new membership (`on_existing: :adopt`), leaves them alone, and the founder of a community never takes the steps.

`/workspaces/:slug/joining` (`Workspaces::JoiningsController`) shows the current step:

1. **Welcome.** The community's name and the admins' welcome (`Workspace#welcome`, set under Settings, shown as plain text by `JoiningHelper#plain_paragraphs`), or a plain line when there is none.
2. **Code of conduct.** The whole code, then a tick box. Unticked, the step answers with an error and stays put. Ticked, it records the agreement for this community.
3. **Mentions.** "Approve my mentions" (the default) or "Okay appearing", for this community only (`Membership#mention_setting`).
4. **Profile.** First and last name, and the years they arrived and left, each of which can be marked approximate. The arrival year is needed; the leaving year may be left empty, for someone still there or who would rather not say. Years run from 1900 to this year, and leaving can’t come before arriving. Photo and emails are links to Settings, for later.

Then `joining_step` is nil and they land on the feed, which welcomes them once.

- **Steps in order.** Each step's form names its step (`step`). A form for any other step redirects to the current one, so a stale or replayed form can't skip the code. The model checks too: `Membership::Joining` raises `OutOfStep` for a step that isn't the current one, under a row lock.
- **The gate.** `WorkspaceScoped#require_finished_joining` sends a member who hasn't finished to the steps from every controller that includes `WorkspaceScoped`, posts and other formats included, saying why unless a notice is already on its way. `MemoryPhotosController`, outside any community page, answers not found to a member still joining (`JoiningGate#joining_unfinished_in?`). Only the steps themselves, leaving (`members#destroy`) and the community-less workspace actions skip it. `spec/code_smells/community_reads_are_joining_gated_spec.rb` lists every skip and every controller outside `WorkspaceScoped` that reads community records, so a new one is reviewed. The gate raises on a missing community rather than letting it through.
- **Validation.** The years are checked only on the profile step (`valid?(:joining_profile)`), so members from before this, and every factory, stay valid.
