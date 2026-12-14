---
trigger: model_decision
description: Read when moving issue statuses (Todo, In progress, In review, Done) or reordering Backlog priority rows in GitHub Project #2 ("Todo app").
---

# GitHub Project #2 (`Todo app`) IDs and Commands

Private user project `users/maldrakar/projects/2` (`docs/process.md` §4, §6, §12):

- **Project ID:** `PVT_kwHOA3sVoc4BsNnw`
- **Status field ID:** `PVTSSF_lAHOA3sVoc4BsNnwzhqcx4I`
  - `Todo`: `f75ad846`
  - `In progress`: `47fc9ee4`
  - `In review`: `4ce51943`
  - `Done`: `98236657`
- **Views:**
  - `Backlog`: `PVTV_lAHOA3sVoc4BsNnwzgMn72I` (table, `is:open`, grouped by Milestone, row order is priority)
  - `Board`: `PVTV_lAHOA3sVoc4BsNnwzgMn8Eg` (filtered to current milestone `M4 Product functionality`)

## Commands

Move an issue's status:
```sh
ITEM_ID=$(gh project item-list 2 --owner maldrakar --format json --limit 100 | jq -r --argjson n "$ISSUE_NUM" '.items[] | select(.content.number == $n) | .id')
gh project item-edit \
  --id "$ITEM_ID" \
  --project-id PVT_kwHOA3sVoc4BsNnw \
  --field-id PVTSSF_lAHOA3sVoc4BsNnwzhqcx4I \
  --single-select-option-id 47fc9ee4
```

Reorder an item in `Backlog` via GraphQL (`afterId: null` moves to top):
```sh
gh api graphql -f query='
  mutation($project: ID!, $item: ID!, $after: ID) {
    updateProjectV2ItemPosition(input: {projectId: $project, itemId: $item, afterId: $after}) {
      items(first: 1) { nodes { id } }
    }
  }' -f project=PVT_kwHOA3sVoc4BsNnw -f item="$ITEM_ID" -f after="$AFTER_ITEM_ID"
```

Sub-issues on epics (`gh` CLI has no built-in flag in 2.93): attach via `gh api graphql` (`addSubIssue`), falling back to a task list in the epic body. Old project #1 is untouched; never modify or delete it without the owner's word.
