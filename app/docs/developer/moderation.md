---
title: Moderation
description: Removal requests, flags, block reports and the block signal, the moderation queue, admin tools, urgent hides, and how moderation routes around an admin with a block involved
keywords: moderation hide memory for me only admin direct hide author note history operator intervention appoint admin owner hide for me personal hide escalate operator removal request remove change keep hide urgent relay anonymous admin block routing audit log 3 days flag report block report signal queue reveal anonymous author history clear removed for cause
---

# Moderation

Members moderate their own space first, by blocking and by asking for removal. Admins step in on requests, flags and urgent cases. This page covers the rules in the models and the admins' screens built on them; the members' screens for hiding, asking and flagging are in [screens](/docs/developer/screens#taking-part).

## Who handles an item

`Moderation.admins_for(workspace, involving:)` answers "which admins hear about this?" for anything involving some members:

- Every current admin of the community, owner included (anyone whose role may manage members).
- **Not an admin who is part of it.** An admin never handles a request they made or one about their own resource.
- **An anonymous memory's author is always part of it.** A flag or request about any resource of an anonymous memory, someone else's perspective included, keeps the memory's author (`hidden_author`) among those involved, so an admin that author blocked is routed around without anyone learning who the author is, and still is once the memory is gone.
- **Not an admin with a block involved.** An admin with a block either way with anyone involved, in this community or an everywhere block, is passed over while another admin is clear.
- **Unless no other admin is clear.** Then the blocked admins handle it, as the spec allows.

If every admin is part of it, as when the only admin wrote the resource, `Moderation.handlers(workspace, involving:)` hands it to the operators instead: the people who run the service (every kept `Operatorship`), who aren't members or admins of any community. An operator who is part of the item, as the one who raised it, the person it is about, or the one who hid it directly, never handles it; if every operator is, nobody does. `handlers` is what each item answers with; an operator acts from outside the community, through the same policies.

Being shown an item and handling it are different. An admin who is part of a removal request or flag about what they wrote still sees it in their queue, like every other admin, but can't act on it (`Moderation::Queue#actionable?`). Nobody is visibly missing, so their absence doesn't point at them. They aren't told who raised it: `raised_by_shown_to?(user)` and `see_who_raised?` on the item's policy allow only the handlers and the person who raised it. A block report or block signal about an admin is never shown to that admin.

`Moderation.routed_to?(admin, workspace, involving:)` asks the same question for one admin. The queue, a member's history and the moderation log all read through it, so an item is never kept from an admin in one place and shown to them in another.

## Removal requests

`RemovalRequest` is one member asking for one resource to be removed or changed, with a reason (encrypted at rest).

- **Who can ask:** any member who can see the resource, except its author, who changes or removes it themselves. One request per person per resource. A resource they hid for themselves still counts as one they can see.
- **Two routes:** ask the author (`recipients: "author"`), a direct, personal ask the author answers, or ask the admins (`"admins"`), who decide. On either route the author sees "removal requested" on their resource and can change or remove it themselves meanwhile.
- **Taking it to the admins:** when the author answers `kept`, or hasn't answered within the 3 days, the requester can pass the request to the admins with `escalate!(by:)`, once. It reopens under the admins with a fresh 3-day clock (`escalated_at` marks it), and the step is logged. If the author says nothing at all, `RemovalRequestEscalationJob` passes the request to the admins itself once the 3 days are up (`escalate_overdue!`, hourly), re-checking under the lock that it is still open and still with the author. `RemovalRequestPolicy#escalate?` allows the requester alone. A `removed` or `changed` answer isn't reopened.
- **The author's answer goes with it:** the author may add a note to `kept` (`decide!("kept", by: author, note:)`, encrypted, up to 1,000 characters). Taking the request on clears the outcome but keeps `author_kept_at` and `author_note`, so `author_history` gives the admins when the author was asked, their answer (`kept`, or `no answer` when the 3 days ran out) with its date, and their note. A request that went straight to the admins has none. `RemovalRequestPolicy#see_author_history?` allows the admins handling it, once it has reached them. The requester's view is unchanged: they already know the author kept it.
- **Anonymous memories:** A request about an anonymous memory's own resource always goes to the admins. Its author hears of it only when an admin relays it (`relay!`), so the requester never learns who wrote it.
- **The relayed author's answer:** once relayed, the request awaits its author's answer (`awaiting_relayed_answer?`) until they give one with `answer_relayed!(answer, by:, note:)`, under the row lock. `removed` settles it and hides the resource; `kept`, with an optional note, hands it back to the admins, who still decide, and the author no longer answers it. Neither names the author: `decided_by` stays empty and the log row has no actor (`answered_by: the author`), so answering never says who wrote it. The admins read the answer and note in `author_history`, as for an escalated request. The requester is never shown to the author.
- **The requester's own hide:** the form's "also hide it from me while this is decided" (`hide_from_me`, on unless they untick it) hides the resource for them alone, as [Hide for me](#hide-for-me) does. It lasts past the answer until they take it off. Unticked, they keep seeing it and can follow what happens. Everyone else still sees it, with no public label.
- **"Removal requested"** shows on the resource for its author and for the admins handling it, while it is open: `MemoryResource#removal_requested_for?(user)`. On an anonymous memory the author sees it only once an admin relays it.
- **Who answers:** the admins handling it, whenever it reaches the admins; the author, when it went only to them, or while a relayed request awaits their answer. `RemovalRequestPolicy#decide?`.
- **The clock:** `due_at` is 3 days after asking, or after being taken to the admins. `RemovalRequest.overdue` lists open requests past it. On the author route, it is what lets the requester take the request on.
- **Outcomes:** `removed`, `changed` or `kept`, through `decide!(outcome, by:)`, once. Removed hides the resource. Kept or changed brings it back only if nothing else still hides it (see [Hiding](#hiding)).
- **Urgent hide:** an admin handling the request can hide the resource at once with `hide_now!(by:)`, while the request is open. It stamps `hid_at` on the request.
- **Answered once, under the row lock, by whoever may:** `decide!`, `hide_now!` and `relay!` lock the request and re-check that it is still open and that the person acting may: the author on the author route, a handler on the admin route. Once a request is with the admins the author can't answer it, even from a copy read before (`NotTheirsToAnswer`). They also re-check that it is still open, so an urgent hide arriving after the answer is refused rather than hiding the resource with nothing left to bring it back.
- **It outlives its resource.** The request keeps who posted the resource (`resource_author`) and whether anonymously (`anonymous`). When the resource is deleted, the request stays with `memory_resource` empty, still on the member's record, in the moderation log, and answerable.
- **What it can be about:** its community is always taken from the resource. A resource that doesn't exist fails with the same error as one the requester can't see, so ids can't be probed.
- **What the requester sees:** their own requests and outcomes, `RemovalRequest.made_by(user)`.

A hidden resource (`memory_resources.hidden_at`) is out of everyone's sight but its author's, who can still download it.

## Hide for me

`MemoryResource#hide_for!(user)` takes a resource out of one person's sight, at once. It isn't a request: nobody is told, nothing is logged, and `show_again_to!(user)` undoes it whenever they like (`PersonalHide`, one row per person and resource). It covers "I don't want to see it"; a removal request covers "I don't want it seen". Account deletion clears a person's hides.

`Memory#hide_for!(user)` does the same for a whole memory in one step: one `PersonalHide` row with `memory_id` (a row names a memory or a resource, never both) takes the memory, its resources, its reflections and its comments out of their sight, including any added later, because each read asks about the memory, not a list of what it had. It is private in the same way, and never for their own memory. `Memory.hidden_for(user)` lists what they hid, and `Memory#show_again_to!(user)` takes off only the whole-memory hide: a resource they had hidden on its own stays hidden.

Not the same as moderation's [hide](#hiding): that takes something out of everyone's sight while the admins decide, and stops additions to a memory. A personal hide changes nothing for anyone else, and the memory takes additions as usual.

`counting_hidden_for_me: true` reads as "count what they hid for themselves as still in sight": it sets their personal hides aside. A step that asks whether *someone else* could see a memory, such as mentioning them, asks with it, so it answers the same whether or not they hid it, and never tells anyone that they did.

A personal hide never costs anyone a moderation right. Flagging (`Flag`, `FlagPolicy#create?` and `#hide_directly?`) and asking for a removal (`RemovalRequestPolicy#create?`) count what the person hid, and handling a flag, a request or a reveal never reads through it. Moderation screens must load their items through these moderation checks, not through `policy_scope` with hides applied. The mentioned person's own pending mentions (`Mention.awaiting_answer_from(user)`) count their hides too, so a mention of them on a memory they hid still waits for their answer instead of lapsing unseen. `spec/code_smells/personal_hides_are_set_aside_only_where_allowed_spec.rb` holds the list of places that may set hides aside.

## Hiding

Several items can hide one resource, so `MemoryResource#bring_back!` clears `hidden_at` only when none still does. What keeps it hidden:

- a removal request on it answered `removed`;
- a flag on it or its memory answered `removed`;
- a removal request or flag that hid it and is still open.

A hide on a whole memory covers the resources it had then (`Flag.hiding` compares the flag's `hid_at` with the resource's `created_at`). While it stands, open or answered `removed`, nothing can be added to that memory: no new resource and no reflection (`Flag.holding`, checked by a `MemoryResource` validation on create). Answered `changed` or `kept`, the memory takes additions again.

So answering one flag or request `changed` or `kept` never brings back a resource another open item hid.

## Flags

`Flag` is a member asking the admins to look at a memory, one of its resources, or a [comment](comments), with a reason (encrypted). Only `Memory`, `MemoryResource` and `Comment` can be flagged (`Flag::FLAGGABLE_TYPES`); anything else, or something that doesn't exist, fails like an item the flagger can't see.

- **Who can flag:** any member who can see it, except its author. Once per person per item.
- **The flagger keeps seeing it.** Unlike a removal request, a flag takes nothing out of sight.
- **Who handles it:** `Moderation.admins_for`, with the flagger and the item's author involved. On an anonymous memory the author is still involved, so a blocked admin is routed around without anyone being told who wrote it.
- **Urgent hide:** `hide_now!(by:)` hides the flagged resource, or every resource of a flagged memory, from everyone but its author, while the flag is open and under its row lock.
- **Resolving:** `resolve!(outcome, by:)`, once, with `removed`, `changed` or `kept`, the words removal requests use. Removed takes the flagged resources out of sight for good, with or without an urgent hide before. Changed or kept brings back what an urgent hide took, unless something else still hides it ([Hiding](#hiding)).
- **Settled by the purge:** when the purge of a deleted memory takes what an open flag or removal request is about, the item closes as `removed`, by nobody, in the same transaction (`settle_by_removal!`, logged like any answer), since a deletion settles it ([Memories](memories#when-a-memory-is-deleted)).
- **Hiding directly:** an admin who comes across something harmful hides it with `Flag.hide_directly!(item, by: admin, reason:)`. That files a flag in their own name and hides at once, so every hide has an item, a reason and an audit row. The admin who raised it is part of it, so another admin decides. In a community with one admin, that admin decides their own direct hide (`hidden_directly`, `Flag#decided_by_its_only_admin?`), so routine hides don't land on the operators. `Flag#involved` leaves them out of it, so the queue, a member's history and the log all agree. It is still logged, and it shows in `Moderation::OperatorQueue#only_admin_hides`. The exception is narrow: only their own direct hide, only while they are the only admin (a second admin takes it over), and never a hide of a reflection on their own anonymous memory, which goes to the operators as before. Deciding the hide doesn't let them learn who wrote an anonymous memory: [revealing an author](#admin-tools) never goes through an item the revealer raised, so their own direct hide is never a way in. That rule has a limit: it doesn't stop an only admin revealing through an item another account raised, such as a flag from a second account of theirs or a removal request from another member. What guards that case is the required reason, the log the other admins read once there are any, and the operators' list of reveals no other admin was shown (`OperatorQueue#reveals`). Because who handles an item can change while it is open, `resolve!` and `hide_now!` re-check under the row lock that the person acting still handles it (`Moderation::Handled::NotTheirsToHandle`), so an only admin who gains a second admin between the policy check and the act is refused. `FlagPolicy#hide_directly?` allows any admin who can see it, except on their own memory.
- **It outlives what it flagged.** The flag keeps who posted the item (`flagged_author`) and whether anonymously (`anonymous`). When the memory or resource is deleted, the flag stays with `flaggable` empty, still on the member's record and still resolvable.

## Block reports

After blocking, the blocker may tell the admins: `Block#report!(reason:, note:)`. The reason is one of harassment, unwanted contact, something they posted, or other; the note is optional and encrypted. Without a report no reason is stored and admins never learn who blocked whom. A report needs a block from the reporter to the person reported, in this community or everywhere, while both are still members of this community, and outlives the block, since the admins were told. A handling admin closes it with `resolve!(by:)`.

## The moderation queue

`Moderation::Queue.new(workspace, admin)` is what one admin has to handle in one community:

- `removal_requests`: open requests to the admins, routed to them or about what they wrote.
- `flags`: open ones, routed to them or about what they wrote.
- `block_reports`: open ones routed to them; never one about them.
- `actionable?(item)`: whether they can act on it. False for an item about what they wrote.
- `reveals`: author reveals by the other admins in the last 30 days, routed like any item about that author, so a reveal is never one admin's secret.
- `block_signals`: each member blocked by three or more current members of this community (blocks made here, or everywhere blocks), as a person and a count, never the names of who blocked. A signal is routed like any item with that person involved, so it is never shown to the admin it is about, and a signal about the only admin isn't shown at all.

`Moderation::OperatorQueue.new(operator)` is what falls to the operators, across every community: open requests, flags and block reports no admin there can handle, the block signal about a community's only admin (with its community), and reveals no other admin of that community was shown. `only_admin_hides` lists, for the same 30 days as reveals, the direct hides a community's only admin decided themselves.

## Admin tools

- **Revealing an anonymous author:** `Memory#reveal_author_to!(admin, reason:, through: item)` returns the author and records an `AuthorReveal` with the reason (encrypted) and the item it went through. Only through an open flag on the memory or on the author's own resource on it, or an open removal request to the admins about the author's own resource, routed to that admin. An item about someone else's perspective on the memory was never about the hidden author, so it doesn't count. So a reveal never happens out of curiosity, never by an admin the item is routed away from, and never by the admin who wrote it. `MemoryPolicy#reveal_author?` asks the same; the model also refuses anyone who isn't a current admin of that community. The reveal keeps its community (`workspace_id`) and whose memory it was (`revealed_author`), so it is still routed once the memory is gone, and the other admins see it in their queue. Every reveal is logged with who, when and which memory, inside the same transaction: if the audit row can't be written, there is no reveal and no author. A reveal outlives the memory (its `memory_id` empties).
- **An operator revealing an anonymous author:** an operator may reveal, by the same rules, through an open item that fell to them in `Moderation::OperatorQueue`: about the memory or the author's own resource, routed to them (an operator who is part of it never is), with a reason, the author returned to them alone, and the audit row written in the same transaction. Admin and operator reveals alike re-read the item under its lock inside that transaction, so an item closed meanwhile is refused. The reveal is marked `by_operator`. It is shown to the operators only (`OperatorQueue#reveals`, never to an operator it is about) and to no admin, in neither the queue nor the moderation log. Its audit row is written with no community (`workspace_id` nil), so it appears in the operations feed and in no community's log, whatever reads those later: the items that fall to operators are the ones every admin is part of, so telling the admins would tell a sole admin who wrote the memory that they had been revealed.
- **Clearing the memories of someone removed for cause:** `Membership#clear_memories_for_cause!(by:)` deletes every memory they posted in this community, anonymous ones too, without listing which, so it never points at who wrote an anonymous one. It is logged with a count. `MembershipPolicy#clear_memories_for_cause?` allows any admin, only after a removal for cause. Deleting one named memory of theirs stays as before (`MemoryPolicy#destroy?`).
- **A member's moderation history:** `Moderation::History.new(membership, viewer: admin)` holds the flags against what they posted, the removal requests upheld against their resources (removed or changed), block reports about them, and how many members block them once it reaches three. What they posted anonymously is left out, since counting it would say who wrote it. Each item is routed like the queue: an admin the queue sends an item past doesn't find it in the history either, and an admin with a block involving the person sees no block count. `MembershipPolicy#moderation_history?` allows any admin, never on their own record.

## Operator intervention

Short of suspending a community, an operator can step in when an admin abuses the role: `OperatorIntervention.carry_out!(operator:, appoint:, as:, remove:, removal:, reason:)` appoints a current member as admin or owner (`as:`), then removes the abusing admin or owner, plainly (`"removed"`) or for cause (`"removed_for_cause"`), in one transaction.

- **The order keeps an owner.** The appointment comes first, so removing a community's only owner works when the appointee is made owner, and raises `Membership::LastOwner`, changing nothing, when they are only made admin. It goes through the template's `change_role!` and `deactivate!`, so the ownership invariants hold as everywhere else.
- **Who may:** a current operator with no place in that community (`OperatorInterventionPolicy#create?`, and the model refuses an operator who is a member there: no self-dealing). The appointee must be another current member of that community, and the appointment must raise their role: an owner can't be appointed admin, nor an admin admin. The person removed must be one of its current admins or owners.
- **Checked as things stand:** inside the transaction, under the workspace's lock, both memberships are re-read before these checks, and after the removal the removed membership must be gone (`NotRemoved` otherwise), so nothing is logged for a removal that didn't happen.
- **Blocks between the appointee and the removed admin** don't stop an intervention; later moderation items about either of them are routed around the block as always.
- **The reason** is required and kept encrypted on the intervention, for the operators (`Moderation::OperatorQueue#interventions`, leaving out a community the reading operator belongs to): it may name the anonymous case behind it. A removal for cause records only "Removed for cause by an operator" on the membership, so the reason never reaches the admins.
- **What is logged:** an `operator_intervention.created` row, written in the transaction, with who was appointed, as what, who was removed and how, never the reason. Operators read it in the operations feed. The community's admins see it in `Moderation::Log`: an operator changed roles here.

## What is logged

Decisions, urgent hides, relays, resolutions, author reveals and clearings are written to the activity log at admin visibility, with who did it and the outcome, never the reason or note. Raising an item is not logged: the item itself is the record.

These rows are part of the act. They are written with `ActivityLog.create!` inside the act's transaction (`Moderation::Audited#audit!`), not through `Trackable#create_activity`, which swallows a failure. If the row can't be written, the decision, hide, reveal or clearing rolls back.

The community feed never shows them. `Moderation::Log.new(workspace, admin).entries` is the one read of these rows, each routed like its item, so an admin the queue sends an item past doesn't read what was done about it either. Log rows follow who handles an item, not who is shown it: an admin who sees an item about what they wrote but can't act on it doesn't read what was done about it, and never reads the reveal of their own memory. A row whose item is gone is left out.

## The admins' screens

Every screen reads through the models above, so an item is shown, routed and refused exactly as the queue, a member's history and the log route it. `Moderation::Routing` answers who handles items in one community from its admins and their blocks read once, so a page routing many items costs the same as one routing a few; `Moderation.admins_for` and `.handlers` delegate to it. Items route by `involved_ids`, so routing loads nobody.

- **Moderation** (`/moderation`, "Moderation" in the feed's links, for admins only, `ModerationPolicy`): `Moderation::Queue` for the reader. Removal requests with their 3-day clock, flags, block reports, the block signal (a count, never who), and the other admins' reveals of the last 30 days with who, when and their reason, never whose memory. An item about what the reader wrote is listed, saying another admin decides it, without its reason or who raised it.
- **An item's page** (`/moderation/flags/:id`, `/moderation/removal_requests/:id`, `/moderation/block_reports/:id`). Found only in this community and only by an admin the queue shows it to (`review?` on its policy); anyone else, an admin it is routed past included, gets the not-found answer an id that never was gets, so an id can't tell an admin that an item routed past them exists. What it is about is read through the item, not through what the admin could otherwise see, and shown while hidden: they can't decide what they can't look at. Its photos come from `/moderation/photos/:id`, served only to an admin whose queue shows a flag or request about that photo or its memory. The reason, who raised it (`see_who_raised?`) and the author's earlier answer (`see_author_history?`) are for those handling it. Answers (`decide?`, `resolve?`), the urgent hide (`hide_now?`) and passing a request to an anonymous author (`relay?`) post to their own small controllers, which re-check under the item's lock: an item closed meanwhile answers "someone else answered it first".
- **Finding out who wrote it** (`/moderation/…/reveal/new`): offered on an open flag or admin-route request about an anonymous memory or its author's own part, to an admin handling it who didn't raise it (`reveal?`). A reason is required. The name is shown on the item's page to that admin alone (`ModerationHelper#my_reveal_through`), never in the queue, the log or to the other admins, who see that it happened, when and why. A second reveal through the same item isn't offered.
- **Hide it now** ("Hide it now" among an admin's actions on a memory, a reflection or a comment, `FlagPolicy#hide_directly?`): `Flag.hide_directly!` with the reason they give.
- **A member's record** (`/members/:id/record`, "Record" on the People screen, `MembershipPolicy#moderation_history?`, never an admin's own): their place here, `Moderation::History` with each item linking to its page, the preset (`change_preset?`, logged at admin visibility), removing them for cause with a reason (`remove_for_cause?`) and, after that, deleting everything they posted here (`clear_memories_for_cause?`), whose page doesn't list or count what goes.
- **Audit log** (`/audit_log`, admins only): `Moderation::AuditLog`, which is `Moderation::Log`'s routed rows with the admin rows about people's place here (role and preset changes, removals, returns, removals for cause with their reason, clearings, never a count) and archiving. Someone leaving on their own isn't an admin's act and isn't listed. A reveal shows its reason, never whose memory it was.
- **Limits:** an admin's changes share 60 an hour; reveals have 10 of their own.

## Reading resources

`MemoryResource.visible_to(user)` is whoever sees the memory, less hidden resources (except their author's own) and resources the viewer hid for themselves (`counting_hidden_for_me: true` keeps those, to ask about them or take the hide off). The memory read guard allows it alongside `Memory.visible_to`, and catches a memory's `resources` read without it. `Mention.visible_to` and `Tagging.visible_to` read through it, so a mention or tag on a hidden resource, or one the viewer hid for themselves, is out of sight too.
