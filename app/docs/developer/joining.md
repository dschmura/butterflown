---
title: Joining a community
description: Inviting someone with a name and a note, the invitation page, signing up with the code of conduct, a new member's four joining steps (welcome, code of conduct, mentions, profile), the gate that holds them there, the community's welcome, and the code of conduct page with its version and contact
keywords: joining onboarding invitation invite note invitee_name code of conduct CodeOfConduct CodeOfConductAcceptance version OPERATOR_CONTACT welcome joining_step Membership::Joining arrived_year left_year approximate mention setting sign up registration save as draft
---

# Joining a community

How someone comes into a community: an admin invites them, they read the invitation, make an account or sign in, and take four short steps before they reach the feed. Admissions and invitations themselves are the template's; see [users and workspaces](/docs/developer/users-and-workspaces).

## Inviting someone

An admin's invitation form (`/workspaces/:slug/invitations/new`) asks for one person at a time: their name, their email, what they can do (the role) and an optional note.

- The name and note are kept with the invitation, encrypted (`Invitation#invitee_name`, `#note`). The People screen shows the name on a pending invitation.
- The note is shown on the invitation page, never in the email. The email still names only the inviter, never the community or anything in it, as the template sends it.
- The form posts `invitation[emails]`, the template's field, so `Invitation.bulk_invite!` keeps every check it makes (blocks, duplicates, the cap). A note or name longer than its limit is cut to fit.

## The invitation page

`/invitations/:token/accept` names the community, who invited them and their role, shows the note, and links to the code of conduct, which the invitee will agree to before joining.

## The code of conduct

`/code-of-conduct` (`CodeOfConductsController`) shows the code to anyone, signed in or not, so an invitee can read it first. Its words are in `config/locales/en/code_of_conduct.en.yml`, rendered by `code_of_conducts/_text`, which the joining step renders too.

- **The version.** `CodeOfConduct::VERSION` is the date the words took effect. Changing the words means a new version: every agreement on record keeps the version it was made under.
- **The contact.** The Contact section shows `OPERATOR_CONTACT`, an email address (linked with `mailto:`) or a web address (`http` or `https`). Anything else shows as words, never as a link. With nothing set, the page says a contact will be listed there. The address is never written into the code.
- **Agreements.** `CodeOfConductAcceptance` records who agreed, to which version, and where: at sign-up (no community) or on joining a community. They go with the account and with the community.
- **Links to it.** The sign-up form, the invitation page, the joining step, and the moderation screens (flagging, asking for removal, answering a request) link to the page.

## Signing up

The magic-link registration form has a tick box: "I agree to the Butterflown code of conduct", with the code linked above it. Without it no account is made and the link stays usable. The agreement is recorded in the same transaction that makes the account.

The tick box is a virtual `User#code_of_conduct` checked with `acceptance` on create. Any other way an account is made (OAuth, the operator, factories) leaves it nil and skips the check. Those people agree when they join a community.

## The joining steps

`Workspace#admit`, the one door for invitations and join links, starts a new member at the first step (`memberships.joining_step = "welcome"`). Someone coming back after leaving starts again, so they agree to the current code. A project invitation that adopts an existing member leaves them alone, and the founder of a community never takes the steps.

`/workspaces/:slug/joining` (`Workspaces::JoiningsController`) shows the current step:

1. **Welcome.** The community's name and the admins' welcome (`Workspace#welcome`, set under Settings), or a plain line when there is none.
2. **Code of conduct.** The whole code, then a tick box. Unticked, the step answers with an error and stays put. Ticked, it records the agreement for this community.
3. **Mentions.** "Approve my mentions" (the default) or "Okay appearing", for this community only (`Membership#mention_setting`).
4. **Profile.** First and last name, and the years they arrived and left, each of which can be marked "About this year". Both years are needed, from 1900 to this year, and leaving can't come before arriving. Photo and emails are links to Settings, for later.

Then `joining_step` is nil and they land on the feed, which welcomes them once.

- **Steps in order.** Each step's form names its step (`step`). A form for any other step redirects to the current one, so a stale or replayed form can't skip the code. The model checks too: `Membership::Joining` raises `OutOfStep` for a step that isn't the current one, under a row lock.
- **The gate.** `WorkspaceScoped#require_finished_joining` sends a member who hasn't finished to the steps from every page in the community, posts included. Only the steps themselves and leaving (`members#destroy`) skip it.
- **Validation.** The years are checked only on the profile step (`valid?(:joining_profile)`), so members from before this, and every factory, stay valid.

## Saving a draft

The new-memory form has "Save as draft" beside "Save memory". It saves the memory as Only me, whatever audience was picked, and drops any people chosen; a hint under the buttons says so. It isn't on the edit form, where the audience is changed in place. A draft shows under "Your drafts" on My Butterflown, and sharing it later is a visibility change.
