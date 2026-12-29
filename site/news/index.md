---
title: News
permalink: /news/
description: >-
  Release notes and library news — new sources, new capabilities, honest
  numbers — one entry per release or development phase, newest first.
---

One entry per release or development phase: what entered the library, what
the tools can now do, and the honest numbers as of each date. Entries are
added at every phase gate (the same pass that re-syncs the rest of this
site from the repository documentation). Subscribe by
[Atom feed]({{ '/feed.xml' | relative_url }}).

## What each release made possible

The questions a reader could newly ask, release by release, newest
first; each release links the post that announced it, and the commands
are described on [Tools]({{ '/tools/' | relative_url }}).

{% for row in site.data.capabilities -%}
{%- if row.url contains "https://" %}{% assign row_url = row.url %}{% else %}{% assign row_url = row.url | relative_url %}{% endif -%}
- **[{{ row.release }}]({{ row_url }})**, {{ row.date | date: "%-d %B %Y" }}: {{ row.capabilities | join: "; " }}.
{% endfor %}

{% assign by_year = site.posts | group_by_exp: "p", "p.date | date: '%Y'" %}
{% for year in by_year %}
## {{ year.name }}

<ul class="news-list">
{% for post in year.items %}
  <li>
    <span class="entry-date">{{ post.date | date: "%-d %B %Y" }}</span>
    <a href="{{ post.url | relative_url }}">{{ post.title }}</a>
    {% if post.description %}— {{ post.description | strip_newlines | strip }}{% endif %}
  </li>
{% endfor %}
</ul>
{% endfor %}
