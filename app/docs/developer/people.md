---
title: People
description: A community's people and each person's page — who may open them, who is listed, and which memories a person's page shows a viewer
keywords: people person page directory members guests years blocked find a person profile
---

# People

A community's **People** page lists everyone in it today, and each name opens that **person's page**: the years they were there and the memories with them, as the viewer can see them. Both are `Workspaces::PeopleController`, at `/workspaces/:slug/people` and `/workspaces/:slug/people/:id`, where the id is the person's membership in that community. Both open in an archived community, which is read-only, not closed.

## Who may open them

`PersonPolicy`: a current member of the community, admins included. A guest may not (the spec's screens table gives the person page to members); a guest finds what was opened to them through the feed and [Browse](browsing). The feed's "People" link and Browse's People section show only to those the policy allows.

## Who is listed

- **Current memberships only**, members and guests alike, by name. A guest is marked "Guest", since members may see who the community's guests are. Someone who has left isn't listed, and their page is not found.
- **Blocks don't change the list.** People who blocked the viewer and people the viewer blocked are both listed, as on the member list (`MembershipPolicy#index?`, closed to guests too) and the people picker ([Screens](screens#sharing-a-memory)), so the list never tells who blocked whom.
- **Years** are the arrival and leaving years from joining, "around 1986" when approximate, and nothing when they gave none (`PeopleHelper#membership_years`).
- **Find a person** sits above the list at any size (`workspaces/memories/_people_filter`, rows marked `data-filter-row`), matching only each name (`data-filter-text`), never the years or "Guest". Without script the whole list stands alone.
- The page asks the database the same number of questions for many people as for a few (`spec/requests/workspaces/people_spec.rb`).

## A person's page

`Memory.featuring(person, viewer:)` (`Memory::Browsing`), newest first, twenty to a page, as feed cards:

- **What they shared under their name**, never one they shared anonymously, which would say who wrote it.
- **What names them:** an approved mention that reads with their name, the same rule as `browse_for(viewer, mentioning:)` ([Tags](tags#finding-memories)). A mention still waiting for their answer isn't found.
- **Always inside `Memory.visible_to(viewer)`**, and leaving out memories by people the viewer blocked, as their feed does.
- **Across a block between the viewer and the person, either way, nothing.** The page then reads exactly like the page of someone with nothing the viewer can see, so it never tells that a block is there.
- **A person who isn't here** (left, or another community's membership, or an id that never was) is not found, alike.

A guest's page opens too, for a member: it shows the memories that name them.
