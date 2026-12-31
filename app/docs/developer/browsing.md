---
title: Browsing and search
description: Finding memories in a community — the search page and its tags, the feed filtered by tags, a memory's tags as links, searching words that are encrypted at rest, and the follow picker's search
keywords: search browse find filter feed tag tags words encrypted query follow picker older memories rate limit
---

# Browsing and search

Every way of finding memories starts from `Memory.visible_to(viewer)` and only narrows it, so nothing found is anything the viewer couldn't already open. Each page leaves out memories by people the viewer blocked, as the feed does.

## The search page

`/workspaces/:slug/search` (`Workspaces::SearchesController`), for anyone who may read the feed, guests too. The search box comes first, then the tags, then the people and the memories a search found, in place. `/workspaces/:slug/browse`, a page of its own once, leads here.

- **Search**, a GET form, so a search is an address that can be kept ([Searching words](#searching-words)).
- **Tags:** the community's words the viewer knows (`Tag.most_used_by`, the most used `TAGS_LISTED` (200)), each a link to the feed filtered by it. The `TAGS_IN_SIGHT` (12) most used stand under the box, and the others fold away behind "more tags", both by name. A word only on what they can't see isn't listed ([Tags](tags)). A word only on memories by someone they blocked is listed, since they can still open those memories, and its feed shows none of them, as the feed never does. A "Find a tag" box narrows those folded away.

## The gallery

`/workspaces/:slug/gallery` (`Workspaces::GalleriesController`, `Memory::Gallery`), for anyone who may read the feed, guests too: the photos on the memories the viewer can see, each memory's together, the newest memory first. A memory's own photos come in their author's order, cover first, then those on its reflections. After the photos come the pictures, video, sound and PDFs in the memory's words or beside them, and its reflections' (`Memory::Gallery::WordFile`), once each is ready: a video by its still, sound and a PDF by what they are and their caption, never a file's name, which could name an anonymous author. Nothing plays there. A memory with one or two shares a row with others (`gallery_layout`). It shows up to six of each memory's (`MemoriesHelper::PHOTOS_SHOWN`), photos as [smaller copies](memories#photos), and each leads to its memory, as its title does.

- **Filters:** `?tag=ID` (or `tag[]=` for several, all needed), with the same answers as [the feed's](#the-feed-filtered-by-tags) (`FiltersByTag`), and `?person=ID`, a membership's, for the memories on [that person's page](people#a-persons-page): members only, and someone who isn't here is not found. Across a block either way it finds nothing, so it never tells that a block is there. `?from=1985&to=1990` keeps the memories that happened in those years, either end left open, the wrong way round put right, and anything that isn't a year ignored. It goes by the year alone, so an undated memory isn't found, nor one whose date is kept from the viewer ([Title, when and where](memories#title-when-and-where)); the years offered follow the same rule. The form offers the words the viewer knows and, to members, the community's people, with no counts. Each filter is behind a button of its own (`galleries/_filter`), all in one form, so they add up. What is chosen stands above the photos, each with its own way off.
- **What is left out:** memories by someone the viewer blocked, as in the feed, and a blocked person's photos and files on someone else's memory, which that memory's page folds away. A reflection hidden by moderation or by the viewer takes its photos with it. An anonymous memory stays, since leaving it out would say who wrote it.
- **Content warnings:** a photo or file with one isn't shown, nor one beside anything warned of by the same person or by the memory's author. A warning on something the viewer can't see counts too, so nothing beside it is shown by mistake. The page says those are on their memory's page.

## The timeline

`/workspaces/:slug/timeline` (`Workspaces::TimelinesController`, `Memory::Timeline`), for anyone who may read the feed, guests too: the memories the viewer can see, a year at a time (`?year=1987`), in the order they happened, each on the card the feed gives it (`workspaces/memories/card`) without the day it was added, which would stand beside the day it happened, the viewer's own drafts among them. With no year in the address it opens at the one with the most the viewer can see (`Memory::Timeline#fullest_year`).

- **The ruler** (`timelines/_ruler`) stands above, every year side by side and as wide as the next, from a little before the first with something in it to this year (`Memory::Timeline#drawn_years`), twenty at least. A year with memories has a bar with how many the viewer can see over it, and an empty one only a mark. The part for what only the viewer can see (their own "Only me" memories, `Memory::Timeline#unshared`) is hollow, told by its shape rather than a colour, said in the year's words, and explained by a line underneath when there is any; the decades are named underneath. Of a gap longer than 80 years, most likely a mistyped year, only the ends are drawn. Pressing a year goes to it, empty or not (`year_ruler_controller.js`). It scrolls sideways where the years don't fit, on a phone always, and opens at the one shown (`chosen_in_view_controller.js`).
- **It is one control, worked like a slider,** because forty years across a screen are too narrow to be links of 44 pixels: press a year, or choose one with the arrow keys (Page Up and Page Down move ten years, Home and End go to either end) and press Enter. A screen reader hears each year with how many memories it has. Without script a plain list of the years stands in for it (`timelines/_go_to_year`).
- **Links beside the year's own heading** go to the nearest earlier and later years with memories. Every way to a year ends at that heading (`timeline_path_to`), and focus goes with it.
- **"Add a memory from 1994"** stands beside a year's heading, or under it when there is nothing there, for whoever may share, up to this year. The form opens with the year filled in (`?year=1994`, `MemoriesController#new`).
- **Order within a year:** the date is encrypted, so it is read and sorted by `Memory::Moment#place_in_year`: a year alone first, then by month and day, a season by its month (spring March, summer June, autumn September, winter December, as the date format counts them).
- **No date** (`?year=undated`) holds the memories without one, the newest first, and those whose date is kept from the viewer (`Memory.undated_for`), so the timeline never tells it. Its count is of both.
- **A content warning** covers the card's words, photo, title and date as in the feed, though the memory is still in its year.

## The feed, filtered by tags

`/workspaces/:slug?tag=ID` (or `tag[]=` for several, all needed) is the feed through `Memory.browse_for(viewer, tags:)`. A box above it says what it is filtered by, with "Show every memory".

A tag the viewer doesn't know (on nothing they can see, another community's, or one that never was), or more than `Tagging::PER_ITEM` at once, is answered as not found, alike, and the answer never names it. So a guessed id never says that a word exists or what it is.

## A memory's tags

On a memory's page each tag, on the memory, a reflection or a photo, is a link to the feed filtered by it. Its name is the word followed by "(memories with this tag)", visually hidden, so the link says where it leads out of context (WCAG 2.4.9).

## Searching words

`/workspaces/:slug/search?q=` (`Workspaces::SearchesController`, `Memory::Search`).

- **What it matches:** a memory's title, when and where, the words of each part the viewer can see (the memory's, and reflections), a photo's caption and description, and the tags on them (a reflection's photos only while its words are shown), ignoring case, accents, spacing and which apostrophe was typed. Never a name: a name would let a search say who wrote an anonymous memory. A part by someone the viewer blocked, which the memory's page folds away, isn't matched either, except an anonymous memory's own words, whose leaving out would say who wrote it.
- **How:** words are encrypted at rest, so no index can hold them. A search reads the viewer's memories here, newest first, `BATCH` at a time, decrypts and matches, and shows up to `SHOWN` (50) matches, reading no more than `READS` (1,000) memories. It reads one match past a page, so it says older memories may match too only when it found more than it shows or left memories unread, and then suggests a narrower word or a tag. What was typed is read up to `LONGEST` (200) characters.
- **What it shows:** a row for each: its cover, when and where, its title or who shared it, and one line of what matched, marked (`Memory::Search#line_for`, `Line#around`). The memory's own words come before a reflection's, a photo's or a tag, which say which they are. When only the title, date or place matched, the opening words stand there. What a content warning covers, its own or one beside it (the gallery's rule, `Memory::Gallery::BEHIND_A_WARNING`), still matches but is never quoted, and a memory warned of shows the warning alone.
- **People:** members (`PersonPolicy#index?`, so never guests) also find the community's people with a name, or a part of one, that starts with what was typed (`Membership.named`; "marie" finds Anne-Marie), the first `PEOPLE_SHOWN` (6) with a link to everyone. Each leads to [that person's page](people#a-persons-page) and nothing more. Memories are still never matched by a name, so an anonymous one isn't found by its author's.
- **Shorter than `SHORTEST` (2) letters** finds nothing and says to type more, as a polite status.
- **After a search** focus lands on the first heading of what was found, which says how many matched, or that none did.
- **Limited:** `SEARCHES_A_MINUTE` (20) a minute a person, counted together with the follow picker's searches (one `SEARCH_SCOPE`); past it, back to the page without a search, with a plain line. Opening the page, with nothing searched for, doesn't count.
- The page asks the database the same number of questions for many matches as for one (`spec/requests/workspaces/browsing_spec.rb`).

## The follow picker's search

On the memory form, "This follows from…" lists the newest `Memory::Linking::PICKER_LIMIT` memories the author may follow. With script, a "Find a memory" box above it asks `/workspaces/:slug/follow_choices?q=` (`Workspaces::FollowChoicesController`) once typing pauses, and the list is replaced in its Turbo Frame by the memories whose words match, older ones too, through the same `Memory::Search`, keeping the one already chosen while it stays in sight. A polite status says how many match, emptied first so the same count is announced again. Without script the newest are offered, as before.

The endpoint answers only the form's frame, to whoever may write that memory (`MemoryPolicy#create?` for a new one, `#update?` for their own), on the same allowance as the search page. Once it is spent, the frame goes back to the newest memories and the status says why, so the form never loses its field. Another author's memory, one that never was and a malformed id are all not found. Saving still checks the choice against `Memory.followable_by` ([Memories](memories)), so the list is never the rule.
