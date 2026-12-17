# Raw HTML

Tags of raw HTML that the native renderer shows. Each other tag does not show, and its text stays.

## Styles that Markdown has too

<b>b</b> and <strong>strong</strong> are bold. <i>i</i>, <em>em</em>, <cite>cite</cite>, <var>var</var>, and <dfn>dfn</dfn> are italic. <s>s</s>, <del>del</del>, and <strike>strike</strike> have a line through them. <code>code</code>, <samp>samp</samp>, and <tt>tt</tt> are code.

## Styles that only HTML has

- Keys: press <kbd>⌘</kbd> <kbd>Shift</kbd> <kbd>K</kbd>, or <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>Delete</kbd>.
- A line under text: <u>underlined</u> and <ins>inserted</ins>.
- A color behind text: <mark>marked text</mark>, also over a line break when the window is narrow: <mark>this marked text goes on for long enough to wrap to the next line of the paragraph</mark>.
- Below and above the line: H<sub>2</sub>O, E = mc<sup>2</sup>, x<sub>i</sub><sup>n</sup>.
- Smaller text: normal and <small>small</small>.
- Together: <b><kbd>Return</kbd></b>, <u><i>underlined italic</i></u>, <mark><b>bold marked</b></mark>, <sup><a href="#raw-html">a raised link</a></sup>.

## In a block of HTML

<p align="center">
  Press <kbd>Space</kbd> to <mark>preview</mark> a file, H<sub>2</sub>O, <u>under</u>.
</p>

## In a table

| Key | Action |
| --- | --- |
| <kbd>⌘</kbd> <kbd>E</kbd> | Edit Mode |
| <kbd>⌘</kbd> <kbd>F</kbd> | <mark>Find</mark> |

## A part that folds

<details>
<summary>A closed part: click to open it</summary>

Markdown in the part: **bold**, a list, and a part in the part.

- one
- two

<details open>
<summary>An open part in it</summary>

It has the attribute `open`.

</details>

</details>

<details>

A part with no summary shows "Details".

</details>

## Quotes, rules, and code

<blockquote>

A quote of HTML has the bar of a quote, with **Markdown** in it.

- one
- two

</blockquote>

<hr>

<pre lang="swift">
let sum = 1 &lt; 2
    // The spaces and the line breaks stay.
</pre>

## A picture for a dark page

A `<picture>` with a `<source>` for `prefers-color-scheme: dark` shows that picture on a dark page and the `<img>` on a light page, as GitHub shows a logo with light letters:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/badge/page-dark-1f2328">
    <img src="https://img.shields.io/badge/page-light-f6f8fa" alt="The look of the page">
  </picture>
</p>

## A table of HTML

A `<table>` is a table, with `align` on its cells, links, pictures, and `<br>` in them, as READMEs show their contributors:

<table>
  <tr>
    <td align="center"><a href="https://github.com/octocat"><img src="https://github.com/octocat.png" width="64" alt="octocat"/><br /><sub><b>The Octocat</b></sub></a></td>
    <td align="center"><a href="https://github.com/github"><img src="https://github.com/github.png" width="64" alt="github"/><br /><sub><b>GitHub</b></sub></a></td>
  </tr>
</table>

A `<th>` row is the header, and `colspan` gives an empty cell after its cell:

<table>
  <thead>
    <tr><th>Key</th><th align="right">Default</th></tr>
  </thead>
  <tbody>
    <tr><td><code>width</code></td><td align="right">720</td></tr>
    <tr><td colspan="2"><em>A cell over two columns</em></td></tr>
  </tbody>
</table>
