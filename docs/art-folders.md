# The two art folders

**The rule:** art the game uses lives in `assets/`. Everything else lives in `ART/`: source files, work in progress, unused art, store-page art.

**Why:** if nothing in the game points at `ART/`, a change there cannot break the game. That lets art-only pull requests skip review and merge by themselves.

Which sprites are new and which are still the old ones: [art-overhaul.md](art-overhaul.md).

## Where it stands today

The split is done in the game files (#55):

- Nothing in the game points into `ART/`. The art the game used from there now lives in `assets/Art/Buildings`, `Characters`, `Environment` and `UI`.
- `ART/.gdignore` exists, so Godot does not import `ART/` and writes no `.import` files there. A `.import` file left in `ART/` on your own machine is harmless; you can delete it.
- CI blocks any new reference from a game file into `ART/`.
- `.github/CODEOWNERS` has a `/ART/` line with no owner.

Two steps are left, both for the repo owner:

1. In `.github/CODEOWNERS`, add the rest of the team back to the `*` line, so their approvals count. Until then only Liam's approval counts once code-owner review is on.
2. On GitHub:
   - **Settings, Rules, Rulesets, "Protect master: pull requests only":** set required approvals to 0 and turn on "Require review from Code Owners". Every file except `ART/` has owners, so everything else still needs an approval.
   - **Settings, General:** turn on "Allow auto-merge".

Until step 2 is done, the art lane below labels an art-only pull request but cannot merge it by itself.

## After that: the art lane

The workflow `.github/workflows/art-lane.yml` switches itself on when `ART/.gdignore` exists on master. Adding art then works like this:

1. On GitHub, open the `ART/` folder and choose **Add file, Upload files**.
2. Drop the files in and choose **Create a new branch and start a pull request**.
3. Press **Create pull request**.

If the pull request only touches `ART/` and comes from a team member, it is labelled `art-only` and merges by itself once the checks pass. If it touches anything else, it waits for a normal review.
