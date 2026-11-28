---
title: Moderation
description: Removal requests, flags, block reports and the block signal, the moderation queue, admin tools, urgent hides, and how moderation routes around an admin with a block involved
keywords: moderation removal request remove change keep hide urgent relay anonymous admin block routing audit log 3 days flag report block report signal queue reveal anonymous author history clear removed for cause
---

# Moderation

Members moderate their own space first, by blocking and by asking for removal. Admins step in on requests, flags and urgent cases. This page covers the rules in the models; the screens come later.

## Who handles an item

`Moderation.admins_for(workspace, involving:)` answers "which admins hear about this?" for anything involving some members:

- Every current admin of the community, owner included (anyone whose role may manage members).
- **Not an admin who is part of it.** An admin never handles a request they made or one about their own resource.
- **Not an admin with a block involved.** An admin with a block either way with anyone involved, in this community or an everywhere block, is passed over while another admin is clear.
- **Unless no other admin is clear.** Then the blocked admins handle it, as the spec allows.

If the only admin is part of it, nobody handles it.

`Moderation.routed_to?(admin, workspace, involving:)` asks the same question for one admin. The queue, a member's history and the moderation log all read through it, so an item is never kept from an admin in one place and shown to them in another.

## Removal requests

`RemovalRequest` is one member asking for one resource to be removed or changed, with a reason (encrypted at rest).

- **Who can ask:** any member who can see the resource, except its author, who changes or removes it themselves. One request per person per resource.
- **Where it goes:** to the author, the admins, or both. A request about an anonymous memory's own resource always goes to the admins. Its author hears of it only when an admin relays it (`relay!`), so the requester never learns who wrote it.
- **The requester stops seeing the resource at once,** and for good, whatever the answer. Everyone else still sees it, with no public label.
- **"Removal requested"** shows on the resource for its author (when the request reaches them) and for the admins handling it, while it is open: `MemoryResource#removal_requested_for?(user)`.
- **Who answers:** the admins handling it, whenever it reaches the admins; the author, when it went only to them. `RemovalRequestPolicy#decide?`.
- **The clock:** `due_at` is 3 days after asking. `RemovalRequest.overdue` lists open requests past it.
- **Outcomes:** `removed`, `changed` or `kept`, through `decide!(outcome, by:)`, once. Removed hides the resource. Kept or changed brings it back only if nothing else still hides it (see [Hiding](#hiding)).
- **Urgent hide:** an admin handling the request can hide the resource at once with `hide_now!(by:)`, while the request is open. It stamps `hid_at` on the request.
- **Answered once, under the row lock:** `decide!`, `hide_now!` and `relay!` lock the request and re-check that it is still open, so an urgent hide arriving after the answer is refused rather than hiding the resource with nothing left to bring it back.
- **It outlives its resource.** The request keeps who posted the resource (`resource_author`) and whether anonymously (`anonymous`). When the resource is deleted, the request stays with `memory_resource` empty, still on the member's record, in the moderation log, and answerable.
- **What it can be about:** its community is always taken from the resource. A resource that doesn't exist fails with the same error as one the requester can't see, so ids can't be probed.
- **What the requester sees:** their own requests and outcomes, `RemovalRequest.made_by(user)`.

A hidden resource (`memory_resources.hidden_at`) is out of everyone's sight but its author's, who can still download it.

## Hiding

Several items can hide one resource, so `MemoryResource#bring_back!` clears `hidden_at` only when none still does. What keeps it hidden:

- a removal request on it answered `removed`;
- a flag on it or its memory that hid it and was answered `acted`;
- a removal request or flag that hid it and is still open.

A hide on a whole memory covers the resources it had then (`Flag.hiding` compares the flag's `hid_at` with the resource's `created_at`). A reflection added later is neither hidden by it nor held back by it.

So dismissing one flag, or answering one request `kept`, never brings back a resource another open item hid.

## Flags

`Flag` is a member asking the admins to look at a memory or one of its resources, with a reason (encrypted). Comments don't exist yet; they will be flaggable too. Only `Memory` and `MemoryResource` can be flagged (`Flag::FLAGGABLE_TYPES`); anything else, or something that doesn't exist, fails like an item the flagger can't see.

- **Who can flag:** any member who can see it, except its author. Once per person per item.
- **The flagger keeps seeing it.** Unlike a removal request, a flag takes nothing out of sight.
- **Who handles it:** `Moderation.admins_for`, with the flagger and the item's author involved. On an anonymous memory the author is still involved, so a blocked admin is routed around without anyone being told who wrote it.
- **Urgent hide:** `hide_now!(by:)` hides the flagged resource, or every resource of a flagged memory, from everyone but its author, while the flag is open and under its row lock.
- **Resolving:** `resolve!(outcome, by:)`, once, with `acted` or `dismissed`. Dismissing brings back what an urgent hide took, unless something else still hides it ([Hiding](#hiding)).
- **It outlives what it flagged.** The flag keeps who posted the item (`flagged_author`) and whether anonymously (`anonymous`). When the memory or resource is deleted, the flag stays with `flaggable` empty, still on the member's record and still resolvable.

## Block reports

After blocking, the blocker may tell the admins: `Block#report!(reason:, note:)`. The reason is one of harassment, unwanted contact, something they posted, or other; the note is optional and encrypted. Without a report no reason is stored and admins never learn who blocked whom. A report needs a block from the reporter to the person reported, in this community or everywhere, while both are still members of this community, and outlives the block, since the admins were told. A handling admin closes it with `resolve!(by:)`.

## The moderation queue

`Moderation::Queue.new(workspace, admin)` is what one admin has to handle in one community, each list holding only items routed to them:

- `removal_requests`: open requests that reach the admins.
- `flags` and `block_reports`: open ones.
- `block_signals`: each member blocked by three or more current members of this community (blocks made here, or everywhere blocks), as a person and a count, never the names of who blocked. A signal is routed like any item with that person involved, so it is never shown to the admin it is about, and a signal about the only admin isn't shown at all.

## Admin tools

- **Revealing an anonymous author:** `Memory#reveal_author_to!(admin, reason:)` returns the author and records an `AuthorReveal` with the reason (encrypted). `MemoryPolicy#reveal_author?` allows any admin, on an anonymous memory; the model also refuses anyone who isn't a current admin of that community. Every reveal is logged with who, when and which memory, inside the same transaction: if the audit row can't be written, there is no reveal and no author. A reveal outlives the memory (its `memory_id` empties).
- **Clearing the memories of someone removed for cause:** `Membership#clear_memories_for_cause!(by:)` deletes every memory they posted in this community, anonymous ones too, without listing which, so it never points at who wrote an anonymous one. It is logged with a count. `MembershipPolicy#clear_memories_for_cause?` allows any admin, only after a removal for cause. Deleting one named memory of theirs stays as before (`MemoryPolicy#destroy?`).
- **A member's moderation history:** `Moderation::History.new(membership, viewer: admin)` holds the flags against what they posted, the removal requests upheld against their resources (removed or changed), block reports about them, and how many members block them once it reaches three. What they posted anonymously is left out, since counting it would say who wrote it. Each item is routed like the queue: an admin the queue sends an item past doesn't find it in the history either, and an admin with a block involving the person sees no block count. `MembershipPolicy#moderation_history?` allows any admin, never on their own record.

## What is logged

Decisions, urgent hides, relays, resolutions, author reveals and clearings are written to the activity log at admin visibility, with who did it and the outcome, never the reason or note. Raising an item is not logged: the item itself is the record.

These rows are part of the act. They are written with `ActivityLog.create!` inside the act's transaction (`Moderation::Audited#audit!`), not through `Trackable#create_activity`, which swallows a failure. If the row can't be written, the decision, hide, reveal or clearing rolls back.

The community feed never shows them. `Moderation::Log.new(workspace, admin).entries` is the one read of these rows, each routed like its item, so an admin the queue sends an item past doesn't read what was done about it either. A reveal is routed away from the memory's author. A row whose item is gone is left out.

## Reading resources

`MemoryResource.visible_to(user)` is whoever sees the memory, less hidden resources (except their author's own) and resources the viewer asked to remove. The memory read guard allows it alongside `Memory.visible_to`, and catches a memory's `resources` read without it. `Tag.visible_to` reads through it, so a tag on a hidden or asked-away resource is out of sight too.
