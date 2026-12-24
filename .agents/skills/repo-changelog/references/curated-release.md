# Curated release

The release section is curated on the release-please branch, after release-please has finished its
run for the latest push to `main`. The most recent curated section is the reference shape.

## Workflow

1. Check out the release PR branch with `gh pr checkout <number>`.
2. Read the generated section and the commits behind it, and rank the outcomes by impact on a user.
3. Write `### Highlights` in impact order (below), directly under the release heading and above the
   first generated group.
4. Run the `nbr-voice` rewrite pass on the highlights.
5. Commit the section as `docs: curate the <version> release notes` and push the branch.
6. Write the section into the PR description with `gh pr edit <number> --body-file <file>`. Keep
   release-please's header line, the `---` lines around the notes, and its footer; the notes between
   them are the section from `CHANGELOG.md`, heading included.

The curation is done when a reader who stops after the highlights knows every change worth acting
on, and the PR description's notes match the `CHANGELOG.md` section line for line.

Any push to `main` makes release-please rebuild the branch and the description, which drops the
curation. Curate last and merge right after.

## Highlights

Highlights are the one place where prose addresses the reader. In order:

1. **Feature blocks** (`#### Name`): the largest outcomes first. Promote undersold work hiding in
   the commit list; a new workflow often matters more than a new option. Show config or usage as a
   code block when the reader will copy it.
2. **Important fixes**: fixes a user would notice or has worked around.
3. **Upgrading from X.Y**: last, one sentence per breaking change and the change as a `diff` block,
   old line `-`, new line `+`.

## Screenshots and clips

A visible feature or fix carries its images directly under its text, one image per line, with the
alt text written as the caption.

- Screenshots and clips are recorded with [`repo-media`](../../repo-media/SKILL.md). Put a clip
  first when it shows the feature better than the stills.
- Each image is a dark and a light file behind one `<picture>` that follows the reader's color
  scheme, the light file as the fallback.

Name them `v<version>-<topic>-dark.webp` and `-light.webp`, next to the others in
`docs/assets/readme/`, and put them on the branch `media` with `docs/assets/tapes/publish.sh`. With
the version in the name, later recordings leave them as they are. Push the branch before the merge.
Keep each `srcset` on one line: GitHub drops a value that spans lines.

<!-- prettier-ignore -->
```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/v<version>-<topic>-dark.webp">
  <img alt="<caption>" src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/v<version>-<topic>-light.webp">
</picture>
```
