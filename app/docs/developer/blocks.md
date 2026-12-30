---
title: Blocks
description: How one member blocks another — what a block hides, where it applies, and why nobody else ever sees it
keywords: block blocks blocker blocked everywhere silent feed hide visibility memory moderation unblock report prompt settings
---

# Blocks

A member can block another member, guest or admin in their community. A block is one step, asks for no reason, and is silent: the blocked person is never told, and admins never see who blocked whom.

## What a block does

When A blocks B:

- B can't see A's memories, even ones B was named on. The block is a clause in `Memory.visible_to` ([Memory Visibility](memory-visibility)) and beats every grant.
- A's feed hides B's memories: `hiding_authors_blocked_by(user)`, chained after `visible_to`. Lists of memories hide them too: the timeline, the gallery, search, and what a memory follows or is followed by ([linked memories](memories#linked-memories)). Elsewhere the spec collapses B's content for A rather than removing it, so `visible_to` alone still returns B's memories to A.
- B's anonymous memories stay in A's feed. Otherwise blocking someone and watching which anonymous memories vanish would reveal who wrote them; blocks are free, silent and reversible, so that would unmask every anonymous author in turn.
- Nothing changes for anyone else. B's memories stay visible to the rest of the community.

Mentions are off both ways between them, and existing mentions read as unnamed: a mention reads unnamed under a block between the person mentioned and whoever mentioned them or the memory's author ([Mentions](mentions)). Filtering memories by a person finds nothing across a block between the viewer and that person ([Tags](tags#finding-memories)).

## Where a block applies

In the community where it was made. With `everywhere`, it applies in every community they share, including ones either joins later.

## Who can see a block

Only the blocker. `BlockPolicy` lets any current member create a block for themselves, and lets only its blocker see, widen to everywhere, or lift it; admins and the owner are refused. Seeing and lifting don't depend on still being a member, so someone who has left the community where they made a block can still lift it. `BlockPolicy::Scope` returns only the viewer's own blocks. `Block` is not `Trackable`, because the activity feed would tell the community.

## The screens

- **Blocking from a person's page.** `Workspaces::People::BlocksController`: the person's page offers "Block", which opens a page saying what changes, that they won't be told, and a tick box for every community they share. It asks no reason. Blocking yourself, someone who has left, someone from another community or an unknown id all get the app's one not-found answer. An archived community still takes blocks: a block protects the blocker and posts nothing. Blocking and unblocking share a limit of 20 an hour, counted together with changes made in Settings.
- **Telling the admins, afterwards.** `Workspaces::People::BlockReportsController`: straight after blocking, the blocker is told they blocked them and asked "Do you want the admins to know?". "Tell the admins" and "No, don't tell them" are two buttons of the same weight in one form; no stores nothing. A yes needs a reason and may carry a note, and the report goes to the moderation queue under the blocker's name ([Moderation](moderation#block-reports)). One open report per person, held by a unique index on open reports, so two arriving together get the same "already" answer; it is offered again from the person's page until the admins have one. Reports are limited to 10 an hour.
- **Only the blocker sees a block.** The person's page tells the blocker "You blocked them", with Unblock and Tell the admins; the People list marks them "Blocked by you". Someone who was blocked sees the blocker's page and the list exactly as anyone else does.
- **Settings.** `Settings::BlocksController` lists the viewer's own blocks in every community, including ones they have left, and widens a block to every community, narrows it back, or lifts it.
- **The private prompt.** `BlockPrompt`: when someone the viewer blocked in another community (not everywhere) is a member here, the community's home asks the viewer once whether to block them here too. Either answer is saved, so it isn't asked again, even after an unblock. Nobody else sees the prompt.

## Comments

Someone's comments are hidden from a person they blocked, and shown collapsed to a person who blocked them ([Comments](comments)). A reflection's writer blocking someone closes that reflection to their comments. A writer whose memory's author blocks them keeps their own reflection, without the memory ([Memories](memories#reflections)).
