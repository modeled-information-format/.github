#!/usr/bin/env python3
"""Unit tests for the pure (IO-free) parts of the catalog-updater engine."""

import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stdout
from types import SimpleNamespace
from unittest.mock import patch

import catalog_update as cu


def setUpModule():
    """Keep Git in the scratch folders: a Git hook sets GIT_DIR and GIT_INDEX_FILE,
    which win over `git -C` and would point the tests at the developer's repository."""
    kept = {name: value for name, value in os.environ.items() if not name.startswith("GIT_")}
    environment = patch.dict(os.environ, kept, clear=True)
    environment.start()
    unittest.addModuleCleanup(environment.stop)


# A fixture catalog: one local entry (must be untouched) + one external entry.
FIXTURE = """\
{
  "name": "attested-delivery",
  "owner": { "name": "attested-delivery" },
  "plugins": [
    {
      "name": "attested-reference",
      "source": "./plugins/attested-reference",
      "keywords": ["reference", "attested", "example"]
    },
    {
      "name": "acme-widgets",
      "source": {
        "source": "git-subdir",
        "repo": "acme/widgets",
        "subdir": "plugins/widgets",
        "ref": "v1.2.3",
        "sha": "1111111111111111111111111111111111111111"
      },
      "keywords": ["widgets"]
    }
  ]
}
"""

NEW_SHA = "2222222222222222222222222222222222222222"


OLD_SHA = "1111111111111111111111111111111111111111"

# Two plugins from ONE repo at the SAME sha — a legitimate git-subdir layout that
# the old global-uniqueness re-pin mishandled.
DUP_FIXTURE = """\
{
  "name": "attested-delivery",
  "plugins": [
    {
      "name": "acme-alpha",
      "source": {
        "source": "git-subdir", "repo": "acme/suite", "subdir": "plugins/alpha",
        "ref": "v1.0.0", "sha": "1111111111111111111111111111111111111111"
      }
    },
    {
      "name": "acme-beta",
      "source": {
        "source": "git-subdir", "repo": "acme/suite", "subdir": "plugins/beta",
        "ref": "v1.0.0", "sha": "1111111111111111111111111111111111111111"
      }
    }
  ]
}
"""

# An external entry that omits the optional `ref` label.
NOREF_FIXTURE = """\
{
  "name": "attested-delivery",
  "plugins": [
    {
      "name": "acme-widgets",
      "source": {
        "source": "git-subdir",
        "repo": "acme/widgets",
        "sha": "1111111111111111111111111111111111111111"
      }
    }
  ]
}
"""


class RepinText(unittest.TestCase):
    def test_rewrites_sha_and_ref_only(self):
        out = cu.repin_text(FIXTURE, "acme-widgets", OLD_SHA, NEW_SHA, "v2.0.0")
        mp = json.loads(out)
        src = mp["plugins"][1]["source"]
        self.assertEqual(src["sha"], NEW_SHA)
        self.assertEqual(src["ref"], "v2.0.0")

    def test_local_entry_and_formatting_preserved(self):
        out = cu.repin_text(FIXTURE, "acme-widgets", OLD_SHA, NEW_SHA, "v2.0.0")
        # The local source line and the inline keywords array are byte-preserved.
        self.assertIn('"source": "./plugins/attested-reference"', out)
        self.assertIn('"keywords": ["reference", "attested", "example"]', out)
        # Only the sha and ref tokens changed; everything else identical.
        expected = FIXTURE.replace(OLD_SHA, NEW_SHA).replace('"ref": "v1.2.3"', '"ref": "v2.0.0"')
        self.assertEqual(out, expected)

    def test_shared_sha_only_targets_named_entry(self):
        # Re-pinning acme-beta must NOT touch acme-alpha, even though both pin the
        # same sha (the old global replace would have hit both / hard-failed).
        out = cu.repin_text(DUP_FIXTURE, "acme-beta", OLD_SHA, NEW_SHA, "v2.0.0")
        mp = json.loads(out)
        self.assertEqual(mp["plugins"][0]["source"]["sha"], OLD_SHA)   # alpha untouched
        self.assertEqual(mp["plugins"][0]["source"]["ref"], "v1.0.0")
        self.assertEqual(mp["plugins"][1]["source"]["sha"], NEW_SHA)   # beta re-pinned
        self.assertEqual(mp["plugins"][1]["source"]["ref"], "v2.0.0")

    def test_inserts_ref_when_absent(self):
        out = cu.repin_text(NOREF_FIXTURE, "acme-widgets", OLD_SHA, NEW_SHA, "v3.0.0")
        src = json.loads(out)["plugins"][0]["source"]
        self.assertEqual(src["sha"], NEW_SHA)
        self.assertEqual(src["ref"], "v3.0.0")  # ref inserted

    def test_rejects_bad_new_sha(self):
        with self.assertRaises(ValueError):
            cu.repin_text(FIXTURE, "acme-widgets", OLD_SHA, "nope", "v2.0.0")

    def test_rejects_missing_entry(self):
        with self.assertRaises(ValueError):
            cu.repin_text(FIXTURE, "no-such-plugin", OLD_SHA, NEW_SHA, "v2.0.0")

    def test_rejects_sha_not_in_entry(self):
        with self.assertRaises(ValueError):
            cu.repin_text(FIXTURE, "acme-widgets", "9999999999999999999999999999999999999999",
                          NEW_SHA, "v2.0.0")

    def test_plugin_named_like_marketplace(self):
        # A plugin whose name equals the marketplace `name` must re-pin its own
        # entry, not mis-segment on the marketplace-level name key.
        fixture = """\
{
  "name": "attested-delivery",
  "owner": { "name": "attested-delivery" },
  "plugins": [
    {
      "name": "attested-delivery",
      "source": {
        "source": "git-subdir", "repo": "a/b", "subdir": "p",
        "ref": "v1", "sha": "1111111111111111111111111111111111111111"
      }
    }
  ]
}
"""
        out = cu.repin_text(fixture, "attested-delivery", OLD_SHA, NEW_SHA, "v2")
        src = json.loads(out)["plugins"][0]["source"]
        self.assertEqual(src["sha"], NEW_SHA)
        self.assertEqual(src["ref"], "v2")


class RepinCompanion(unittest.TestCase):
    """The Codex catalog moves with the Claude one, matched by source, not name."""

    CODEX = json.dumps({
        "name": "mp",
        "plugins": [
            {"name": "root", "source": {"source": "url", "url": "https://github.com/acme/suite.git",
                                        "ref": "v1.0.0", "sha": OLD_SHA}},
            {"name": "manifest-name", "source": {"source": "git-subdir", "url": "https://github.com/acme/suite.git",
                                                 "path": "plugins/beta", "ref": "v1.0.0", "sha": OLD_SHA}},
            {"name": "local", "source": {"source": "local", "path": "./plugins/local"}},
        ],
    }, indent=2) + "\n"

    def pins(self, raw):
        return [p["source"].get("sha") for p in json.loads(raw)["plugins"]]

    def test_matches_by_repo_and_path_despite_different_name(self):
        src = {"source": "git-subdir", "repo": "Acme/Suite", "subdir": "plugins/beta", "sha": OLD_SHA}
        out = cu.repin_companion(self.CODEX, src, NEW_SHA, "v2.0.0")
        self.assertEqual(self.pins(out), [OLD_SHA, NEW_SHA, None])
        self.assertEqual(json.loads(out)["plugins"][1]["source"]["ref"], "v2.0.0")

    def test_github_source_matches_url_source(self):
        out = cu.repin_companion(self.CODEX, {"source": "github", "repo": "acme/suite"}, NEW_SHA, "v2.0.0")
        self.assertEqual(self.pins(out), [NEW_SHA, OLD_SHA, None])

    def test_lagging_companion_is_brought_level(self):
        lagging = self.CODEX.replace(OLD_SHA, "3" * 40)
        out = cu.repin_companion(lagging, {"source": "github", "repo": "acme/suite", "sha": OLD_SHA}, NEW_SHA, "v2.0.0")
        self.assertEqual(self.pins(out)[0], NEW_SHA)

    def test_missing_entry_raises(self):
        with self.assertRaises(ValueError):
            cu.repin_companion(self.CODEX, {"source": "github", "repo": "acme/other"}, NEW_SHA, "v2.0.0")


class ModeUpdateFiles(unittest.TestCase):
    """mode_update hands open_pr every catalog the marketplace carries."""

    def run_update(self, codex):
        claude = json.dumps({"plugins": [{"name": "root", "source": {
            "source": "github", "repo": "acme/suite", "ref": "v1.0.0", "sha": OLD_SHA}}]}, indent=2)
        cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as d:
            os.chdir(d)
            try:
                with open("mp.json", "w", encoding="utf-8") as fh:
                    fh.write(claude)
                if codex:
                    os.makedirs(os.path.dirname(cu.CODEX_MARKETPLACE))
                    with open(cu.CODEX_MARKETPLACE, "w", encoding="utf-8") as fh:
                        fh.write(codex)
                with patch.object(cu, "latest_release", return_value={"tag_name": "v2.0.0"}), \
                     patch.object(cu, "tag_to_commit_sha", return_value=NEW_SHA), \
                     patch.object(cu, "verify_release", return_value={"ok": True, "checks": []}), \
                     patch.object(cu, "open_pr") as opened:
                    self.assertEqual(cu.mode_update("o/mp", "mp.json", [], False), 0)
            finally:
                os.chdir(cwd)
        return opened

    def test_both_catalogs_in_one_pr(self):
        files = self.run_update(RepinCompanion.CODEX).call_args.args[2]
        self.assertEqual(set(files), {"mp.json", cu.CODEX_MARKETPLACE})
        for text in files.values():
            self.assertEqual(json.loads(text)["plugins"][0]["source"]["sha"], NEW_SHA)

    def test_claude_only_marketplace_unchanged(self):
        self.assertEqual(set(self.run_update(None).call_args.args[2]), {"mp.json"})

    def test_codex_catalog_missing_the_plugin_opens_nothing(self):
        self.run_update('{"plugins": []}').assert_not_called()


class ModeVerifyPin(unittest.TestCase):
    """The release that is verified must be the one that the pinned commit belongs to."""

    PIN = "1" * 40  # what FIXTURE pins, with ref v1.2.3

    def run_verify(self, commits, catalog=FIXTURE, releases=("v1.2.3",)):
        """Admission with a stand-in for `gh`. `commits` maps what is asked for to
        the commit that GitHub answers; anything else is not found."""
        def gh(*args, **_):
            if "--paginate" in args:
                return SimpleNamespace(returncode=0, stdout="\n".join(releases), stderr="")
            name = args[1].removeprefix("repos/acme/widgets/commits/")
            if name in commits:
                return SimpleNamespace(returncode=0, stdout=commits[name] + "\n", stderr="")
            return SimpleNamespace(returncode=1, stdout='{"message":"No commit found"}', stderr="")

        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "marketplace.json")
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(catalog)
            cu.git("init", "--quiet", tmp)
            with patch.object(cu, "gh", side_effect=gh), \
                 patch.object(cu, "verify_release", return_value={"ok": True, "checks": []}) as verified, \
                 redirect_stdout(io.StringIO()) as out:
                code = cu.mode_verify("own/marketplace", path, [("p", None)])
        return code, out.getvalue(), verified

    def test_tag_of_the_pinned_commit_passes(self):
        code, _, verified = self.run_verify({"refs/tags/v1.2.3": self.PIN})
        self.assertEqual(code, 0)
        verified.assert_called_once_with("acme/widgets", "v1.2.3", self.PIN, [("p", None)])

    def test_tag_of_another_commit_fails_and_names_both(self):
        code, out, verified = self.run_verify({"refs/tags/v1.2.3": NEW_SHA})
        self.assertEqual(code, 1)
        self.assertIn("::error::acme-widgets", out)
        self.assertIn(self.PIN, out)
        self.assertIn(NEW_SHA, out)
        verified.assert_not_called()

    def test_unreadable_tag_fails(self):
        code, out, verified = self.run_verify({})
        self.assertEqual(code, 1)
        self.assertIn("v1.2.3", out)
        verified.assert_not_called()

    def test_branch_with_the_name_of_the_tag_does_not_count(self):
        # `commits/<name>` also finds branches; only `refs/tags/` names a tag.
        code, _, _ = self.run_verify({"v1.2.3": self.PIN})
        self.assertEqual(code, 1)

    def test_entry_without_a_pin_fails(self):
        catalog = FIXTURE.replace(self.PIN, "")
        code, out, _ = self.run_verify({"refs/tags/v1.2.3": NEW_SHA}, catalog)
        self.assertEqual(code, 1)
        self.assertIn("(unpinned)", out)

    def test_entry_without_a_ref_is_verified_by_the_tag_of_its_commit(self):
        catalog = FIXTURE.replace('        "ref": "v1.2.3",\n', "")
        commits = {"refs/tags/v2.0.0": NEW_SHA, "refs/tags/v1.2.3": self.PIN}
        code, _, verified = self.run_verify(commits, catalog, ("v2.0.0", "v1.2.3"))
        self.assertEqual(code, 0)
        self.assertEqual(verified.call_args.args[1], "v1.2.3")

    def test_entry_without_a_ref_ignores_a_branch_named_like_another_release(self):
        catalog = FIXTURE.replace('        "ref": "v1.2.3",\n', "")
        commits = {"v2.0.0": self.PIN, "refs/tags/v2.0.0": NEW_SHA, "refs/tags/v1.2.3": self.PIN}
        code, _, verified = self.run_verify(commits, catalog, ("v2.0.0", "v1.2.3"))
        self.assertEqual(code, 0)
        self.assertEqual(verified.call_args.args[1], "v1.2.3")

    def test_annotated_tag_passes(self):
        # What GitHub answers for an annotated tag: the ref endpoint gives the id of
        # the tag object, `commits/tags/<tag>` finds nothing, and only
        # `commits/refs/tags/<tag>` gives the commit.
        answers = {"repos/acme/widgets/git/ref/tags/v1.2.3": "3" * 40, "refs/tags/v1.2.3": self.PIN}
        code, _, _ = self.run_verify(answers)
        self.assertEqual(code, 0)


class GhStandIn(unittest.TestCase):
    """Both modes from the command line down, with a stand-in for `gh`.

    acme/widgets has one release, v1.2.3, whose tag points to TAGGED and whose only
    artifact was built from `built_from`. gitlab.com and other repos have nothing."""

    TAGGED = "1" * 40

    def run_mode(self, mode, source, built_from=TAGGED, own="own/marketplace", more=()):
        def gh(*args, **_):
            def answer(code, out=""):
                return SimpleNamespace(returncode=code, stdout=out, stderr="")

            if args[0] == "api" and args[1] == "repos/acme/widgets/releases/latest":
                return answer(0, '{"tag_name": "v1.2.3"}')
            if args[0] == "api" and args[1] == "repos/acme/widgets/commits/refs/tags/v1.2.3":
                return answer(0, self.TAGGED + "\n")
            if args[0] == "api" and args[1] == "repos/acme/widgets/commits/v1.2.3":
                return answer(0, "4" * 40 + "\n")  # a branch with the name of the tag
            if args[:5] == ("release", "download", "v1.2.3", "--repo", "acme/widgets"):
                with open(os.path.join(args[args.index("--dir") + 1], "widgets.tgz"), "w") as fh:
                    fh.write("invented")
                return answer(0)
            if args[:2] == ("attestation", "verify"):
                # As gh does: without --source-digest, any source commit is good.
                wanted = args[args.index("--source-digest") + 1] if "--source-digest" in args else built_from
                return answer(0 if wanted == built_from else 1, "[]")
            return answer(1)

        catalog = json.dumps({"plugins": [{"name": "widgets", "source": source}, *more]}, indent=2)
        cwd = os.getcwd()
        with tempfile.TemporaryDirectory() as tmp:
            with open(os.path.join(tmp, "mp.json"), "w", encoding="utf-8") as fh:
                fh.write(catalog)
            cu.git("init", "--quiet", tmp)
            os.chdir(tmp)
            try:
                with patch.object(cu, "gh", side_effect=gh), patch.object(cu, "open_pr") as opened, \
                     redirect_stdout(io.StringIO()) as out:
                    code = cu.main(["--mode", mode, "--repo", own, "--marketplace", "mp.json"])
            finally:
                os.chdir(cwd)
        return code, out.getvalue(), opened


class OwnRepoEntry(GhStandIn):
    OWN = {"source": "github", "repo": "acme/widgets"}

    def test_pinned_own_entry_is_verified(self):
        code, out, _ = self.run_mode("verify", {**self.OWN, "ref": "v1.2.3", "sha": NEW_SHA}, own="acme/widgets")
        self.assertEqual(code, 1, out)
        self.assertIn(f"but the entry pins {NEW_SHA}", out)

    def test_own_entry_with_only_a_ref_or_only_a_sha_is_verified(self):
        for pin in ({"ref": "v1.2.3"}, {"ref": "some-branch"}, {"sha": NEW_SHA}, {"sha": ""}):
            with self.subTest(pin):
                self.assertEqual(self.run_mode("verify", {**self.OWN, **pin}, own="acme/widgets")[0], 1)

    def test_own_entry_pinned_to_its_release_passes(self):
        code, out, _ = self.run_mode("verify", {**self.OWN, "ref": "v1.2.3", "sha": self.TAGGED}, own="acme/widgets")
        self.assertEqual(code, 0, out)
        self.assertIn("attestations verified", out)

    def test_own_entry_with_nothing_to_pin_passes_in_both_modes(self):
        for mode in ("verify", "update"):
            with self.subTest(mode):
                code, out, opened = self.run_mode(mode, self.OWN, own="acme/widgets")
                self.assertEqual(code, 0, out)
                self.assertNotIn("::warning::", out)
                opened.assert_not_called()

    def test_update_does_not_crash_on_an_own_entry_without_a_sha(self):
        code, _, opened = self.run_mode("update", {**self.OWN, "ref": "v1.2.3"}, own="acme/widgets")
        self.assertEqual(code, 0)
        opened.assert_not_called()


class TwoAddresses(GhStandIn):
    PIN = {"ref": "v1.2.3", "sha": "1" * 40}
    OTHER = ("https://github.com/acme/other.git", "https://gitlab.example/acme/widgets.git",
             "https://github.com.example/acme/widgets", "acme/other")

    def test_different_repositories_are_refused(self):
        for kind in ("github", "url", "git-subdir"):
            for url in self.OTHER:
                with self.subTest(kind=kind, url=url):
                    code, out, _ = self.run_mode(
                        "verify", {"source": kind, "repo": "acme/widgets", "url": url, **self.PIN})
                    self.assertEqual(code, 1, out)
                    self.assertIn("::error::widgets", out)

    def test_different_repositories_are_not_repinned(self):
        code, out, opened = self.run_mode("update", {
            "source": "url", "repo": "acme/widgets", "url": self.OTHER[0], "ref": "v1", "sha": NEW_SHA})
        self.assertEqual(code, 0)
        self.assertIn("do not name the same repository", out)
        opened.assert_not_called()

    def test_two_spellings_of_one_repository_pass(self):
        for url in ("https://github.com/Acme/Widgets.git", "git@github.com:acme/widgets.git", "acme/widgets"):
            with self.subTest(url):
                code, out, _ = self.run_mode(
                    "verify", {"source": "git-subdir", "repo": "acme/widgets", "url": url, **self.PIN})
                self.assertEqual(code, 0, out)


class SourceTypes(GhStandIn):
    """An entry is local, verified, or refused; none is passed over in silence."""

    UNVERIFIABLE = (
        {"source": "npm", "package": "widgets"},
        {"source": "archive", "url": "https://files.example/widgets.zip"},
        {"source": "command", "command": "widgets path"},
        {"source": "invented"}, {"source": ["github"]}, {}, None,
        "widgets", "https://files.example/widgets", "/widgets", "",
        "..", "./..", "./../widgets", "./plugins/../../widgets", ".\\..\\widgets",
    )

    def test_a_type_that_cannot_be_verified_is_refused(self):
        for source in self.UNVERIFIABLE:
            with self.subTest(source):
                code, out, _ = self.run_mode("verify", source)
                self.assertEqual(code, 1, out)
                self.assertIn("::error::widgets: source", out)
                self.assertNotIn("no external plugin entries", out)

    def test_update_names_and_leaves_it(self):
        for source in self.UNVERIFIABLE:
            with self.subTest(source):
                code, out, opened = self.run_mode("update", source)
                self.assertEqual(code, 0, out)
                self.assertIn("::warning::widgets: source", out)
                opened.assert_not_called()

    def test_a_local_entry_passes_in_both_modes(self):
        for mode in ("verify", "update"):
            for source in ("./plugins/widgets", "./", "."):
                with self.subTest(mode=mode, source=source):
                    code, out, _ = self.run_mode(mode, source)
                    self.assertEqual(code, 0, out)
                    self.assertNotIn("::warning::", out)

    def test_a_bare_name_is_local_only_under_a_plugin_root(self):
        self.assertIsNone(cu.unverifiable_source("widgets", "./plugins"))
        self.assertIsNone(cu.unverifiable_source("widgets", "plugins"))
        for source, root in (("team/widgets", "./plugins"), ("..", "./plugins"), ("widgets", "../plugins"),
                             ("widgets", "https://files.example"), ("widgets", "/plugins"), ("widgets", ["plugins"])):
            with self.subTest(source=source, root=root):
                self.assertIsNotNone(cu.unverifiable_source(source, root))

    def test_text_from_the_catalog_stays_on_one_line(self):
        _, out, _ = self.run_mode("verify", "./widgets", more=[
            {"name": "a\n::notice::b", "source": self.UNVERIFIABLE[0]}])
        self.assertEqual(len(out.splitlines()), 1, out)
        self.assertIn("::error::a%0A::notice::b: source type 'npm'", out)

    def test_other_entries_are_still_verified_and_updated(self):
        good = {"source": "github", "repo": "acme/widgets", "ref": "v1.2.3"}
        bad = {"name": "bad", "source": self.UNVERIFIABLE[0]}
        code, out, _ = self.run_mode("verify", {**good, "sha": self.TAGGED}, more=[bad])
        self.assertEqual(code, 1, out)
        self.assertIn("::error::bad", out)
        self.assertIn("widgets: acme/widgets@v1.2.3 attestations verified", out)
        self.run_mode("update", {**good, "sha": NEW_SHA}, more=[bad])[2].assert_called_once()


class Submodules(unittest.TestCase):
    """An entry from the marketplace's own files brings in no other repository."""

    LOCAL = "./plugins/widgets"
    OWN = {"source": "git-subdir", "url": "own/marketplace", "path": "plugins/widgets"}

    def verify(self, source, submodule=None, checked_out=False, index=True, metadata=None, subdir=""):
        """Admission of one entry in a scratch marketplace."""
        with tempfile.TemporaryDirectory() as tmp:
            root = os.path.join(tmp, subdir)
            for folder in (".claude-plugin", "plugins/widgets"):
                os.makedirs(os.path.join(root, folder))
            catalog = os.path.join(root, ".claude-plugin", "marketplace.json")
            with open(catalog, "w", encoding="utf-8") as fh:
                json.dump({"metadata": metadata or {}, "plugins": [{"name": "widgets", "source": source}]}, fh)
            if index:
                cu.git("init", "--quiet", tmp)
                cu.git("-C", tmp, "add", "-A")
            if submodule:
                cu.git("-C", tmp, "update-index", "--add", "--cacheinfo", f"160000,{'5' * 40},{submodule}")
                if checked_out:
                    cu.git("init", "--quiet", os.path.join(tmp, submodule))
            with redirect_stdout(io.StringIO()) as out:
                code = cu.main(["--mode", "verify", "--repo", "own/marketplace", "--marketplace", catalog])
        return code, out.getvalue()

    def test_refused_when_the_marketplace_has_a_submodule(self):
        for source in (self.LOCAL, "./", self.OWN, {"source": "github", "repo": "own/marketplace"}):
            for submodule in ("plugins/widgets", "plugins/Widgets", "elsewhere", "caf\u00e9\r"):
                for checked_out in (False, True):
                    with self.subTest(source=source, submodule=submodule, checked_out=checked_out):
                        code, out = self.verify(source, submodule, checked_out)
                        self.assertEqual(code, 1, out)
                        self.assertIn("::error::widgets: the marketplace has the submodule", out)

    def test_bare_name_and_a_marketplace_in_a_subdirectory_are_refused_too(self):
        self.assertEqual(self.verify("widgets", "elsewhere", metadata={"pluginRoot": "./plugins"})[0], 1)
        self.assertEqual(self.verify(self.LOCAL, "elsewhere", subdir="market")[0], 1)

    def test_passes_without_a_submodule(self):
        for source in (self.LOCAL, "./", self.OWN):
            with self.subTest(source):
                code, out = self.verify(source)
                self.assertEqual(code, 0, out)

    def test_refused_outside_a_git_checkout(self):
        code, out = self.verify(self.LOCAL, index=False)
        self.assertEqual(code, 1, out)
        self.assertIn("not a readable Git checkout", out)


class SourceCommit(GhStandIn):
    """The artifact must be built from the commit that is pinned."""

    SOURCE = {"source": "github", "repo": "acme/widgets", "ref": "v1.2.3"}

    def test_artifact_of_another_commit_is_refused(self):
        code, out, _ = self.run_mode("verify", {**self.SOURCE, "sha": self.TAGGED}, built_from="3" * 40)
        self.assertEqual(code, 1, out)
        self.assertIn(f"no asset built from {self.TAGGED}", out)

    def test_artifact_of_the_pinned_commit_passes(self):
        self.assertEqual(self.run_mode("verify", {**self.SOURCE, "sha": self.TAGGED})[0], 0)

    def test_update_does_not_pin_a_release_built_from_another_commit(self):
        _, out, opened = self.run_mode("update", {**self.SOURCE, "sha": NEW_SHA}, built_from="3" * 40)
        self.assertIn("NOT re-pinning", out)
        opened.assert_not_called()

    def test_update_pins_the_commit_of_the_tag(self):
        # Not of the branch with the same name.
        _, out, opened = self.run_mode("update", {**self.SOURCE, "sha": NEW_SHA})
        opened.assert_called_once()
        files, body = opened.call_args.args[2], opened.call_args.args[4]
        self.assertEqual(json.loads(files["mp.json"])["plugins"][0]["source"]["sha"], self.TAGGED, out)
        self.assertIn(f"--source-digest {self.TAGGED}", body)


class BranchSlug(unittest.TestCase):
    def test_git_invalid_forms_normalized(self):
        cases = {
            "acme/widgets:beta": "acme-widgets-beta",   # slashes/colon → -
            "my plugin": "my-plugin",                   # space → -
            "..dots..": "dots",                         # collapse + strip dots
            ".hidden": "hidden",                         # leading dot
            "trailing.": "trailing",                     # trailing dot
            "weird.lock": "weird",                       # trailing .lock
            "！！！": "plugin",                           # all-invalid → fallback
        }
        for raw, want in cases.items():
            self.assertEqual(cu.branch_slug(raw), want, raw)
        # No result starts/ends with '.' or '-', has '..', or ends with '.lock'.
        for raw in cases:
            s = cu.branch_slug(raw)
            self.assertFalse(s.startswith((".", "-")) or s.endswith((".", "-")))
            self.assertNotIn("..", s)
            self.assertFalse(s.endswith(".lock"))


class ExternalEntries(unittest.TestCase):
    def test_only_object_external_sources(self):
        mp = json.loads(FIXTURE)
        entries = cu.external_entries(mp)
        self.assertEqual([i for i, _ in entries], [1])
        self.assertEqual(entries[0][1]["name"], "acme-widgets")

    def test_self_hosting_entry_excluded_when_own_repo_given(self):
        # A plugin's own marketplace.json listing itself, unpinned (no sha) —
        # exactly mif-docs-plugin's real .claude-plugin/marketplace.json shape.
        # Without own_repo this crashed mode_update with "sha '' not found in
        # entry" (issue: hub's full org scan matches every self-hosting repo).
        mp = json.loads("""
        {
          "name": "mif-docs",
          "plugins": [
            {
              "name": "mif-docs",
              "source": {
                "source": "github",
                "repo": "modeled-information-format/mif-docs-plugin"
              }
            }
          ]
        }
        """)
        entries = cu.external_entries(mp, "modeled-information-format/mif-docs-plugin")
        self.assertEqual(entries, [])

    def test_own_repo_none_does_not_exclude_anything(self):
        # mode_verify's admission caller (catalog-admission.yml) passes its own
        # repo, but a bare call (no own_repo) must keep prior behavior exactly.
        mp = json.loads(FIXTURE)
        entries = cu.external_entries(mp, None)
        self.assertEqual([i for i, _ in entries], [1])

    def test_external_entry_from_a_different_repo_is_never_excluded(self):
        # own_repo must only exclude a TRUE self-reference, never an unrelated
        # external entry that happens to share no relation to the marketplace.
        mp = json.loads(FIXTURE)
        entries = cu.external_entries(mp, "someone-else/unrelated-repo")
        self.assertEqual([i for i, _ in entries], [1])

    def test_self_hosting_exclusion_normalizes_trailing_slash_and_case(self):
        # own_repo can arrive from a repository_dispatch client_payload with a
        # trailing slash or different case; source_repo() already normalizes
        # its side, own_repo must be normalized the same way or the exclusion
        # silently stops matching and the original crash reappears.
        mp = json.loads("""
        {
          "name": "mif-docs",
          "plugins": [
            {
              "name": "mif-docs",
              "source": {
                "source": "github",
                "repo": "Modeled-Information-Format/Mif-Docs-Plugin"
              }
            }
          ]
        }
        """)
        entries = cu.external_entries(mp, "modeled-information-format/mif-docs-plugin/")
        self.assertEqual(entries, [])


class ParsePredicates(unittest.TestCase):
    def test_uri_only(self):
        self.assertEqual(cu.parse_predicates("https://slsa.dev/provenance/v1"),
                         [("https://slsa.dev/provenance/v1", None)])

    def test_uri_with_signer_and_multiline(self):
        spec = "https://slsa.dev/provenance/v1\nhttps://ex/sast/v1 owner/.github/.github/workflows/x.yml"
        self.assertEqual(
            cu.parse_predicates(spec),
            [("https://slsa.dev/provenance/v1", None),
             ("https://ex/sast/v1", "owner/.github/.github/workflows/x.yml")],
        )

    def test_empty_fails_closed(self):
        with self.assertRaises(ValueError):
            cu.parse_predicates("   ")


class RenderBody(unittest.TestCase):
    def test_contains_bump_and_attestations(self):
        evidence = {
            "ok": True,
            "subject": "widgets-2.0.0.tgz",
            "digest": "sha256:abc",
            "checks": [{"predicate": "https://slsa.dev/provenance/v1",
                        "signer": "repo:acme/widgets", "ok": True, "output": "Verified"}],
        }
        body = cu.render_pr_body(
            "acme-widgets", "acme/widgets", "v1.2.3", "v2.0.0",
            "1111111111111111111111111111111111111111", NEW_SHA,
            {"html_url": "https://example/r", "published_at": "2026-06-22T00:00:00Z"},
            evidence,
        )
        self.assertIn("acme-widgets", body)
        self.assertIn("v1.2.3` → `v2.0.0", body)
        self.assertIn("✅ verified", body)
        self.assertIn("widgets-2.0.0.tgz", body)
        self.assertIn("gh attestation verify", body)
        # Repo-signed provenance: re-verify command must NOT add --signer-workflow.
        self.assertNotIn("--signer-workflow", body)

    def test_reverify_includes_signer_for_seam_signed(self):
        evidence = {
            "ok": True, "subject": "w.tgz", "digest": "sha256:abc",
            "checks": [
                {"predicate": "https://slsa.dev/provenance/v1",
                 "signer": "repo:acme/widgets", "ok": True, "output": "ok"},
                {"predicate": "https://ex/sast/v1",
                 "signer": "owner/.github/.github/workflows/reusable-attest-scan.yml",
                 "ok": True, "output": "ok"},
            ],
        }
        body = cu.render_pr_body(
            "acme-widgets", "acme/widgets", "v1", "v2",
            "1111111111111111111111111111111111111111", NEW_SHA, {}, evidence,
        )
        # The seam-signed predicate's re-verify line carries its signer-workflow;
        # the repo-signed one does not.
        self.assertIn("--signer-workflow owner/.github/.github/workflows/reusable-attest-scan.yml", body)




class ApprovePr(unittest.TestCase):
    """approve_pr() posts an approving review under a DIFFERENT identity's
    token (a bot can never approve its own PR) and reports success/failure
    so a caller can warn rather than silently proceed on a PR that may still
    be stuck on the review requirement."""

    def test_success_calls_gh_with_overridden_env_and_returns_true(self):
        with patch.object(cu, "gh", return_value=SimpleNamespace(returncode=0)) as mock_gh:
            ok = cu.approve_pr("owner/repo", "42", "the-approve-token")
        self.assertTrue(ok)
        mock_gh.assert_called_once()
        args, kwargs = mock_gh.call_args
        self.assertEqual(args[:5], ("pr", "review", "42", "--repo", "owner/repo"))
        self.assertIn("--approve", args)
        self.assertEqual(kwargs["env"], {"GH_TOKEN": "the-approve-token"})
        self.assertFalse(kwargs["check"])

    def test_failure_returns_false(self):
        with patch.object(cu, "gh", return_value=SimpleNamespace(returncode=1)):
            ok = cu.approve_pr("owner/repo", "42", "the-approve-token")
        self.assertFalse(ok)


class SourceRepo(unittest.TestCase):
    def test_repo_field(self):
        self.assertEqual(cu.source_repo({"repo": "o/r"}), "o/r")

    def test_url_field(self):
        self.assertEqual(cu.source_repo(
            {"url": "https://github.com/modeled-information-format/.github.git"}),
            "modeled-information-format/.github")

    def test_url_no_suffix(self):
        self.assertEqual(cu.source_repo({"url": "https://github.com/o/r"}), "o/r")

    def test_url_trailing_slash_and_git(self):
        self.assertEqual(cu.source_repo({"url": "https://github.com/o/r.git/"}), "o/r")
        self.assertEqual(cu.source_repo({"repo": " o/r/ "}), "o/r")

    def test_ssh_urls_and_shorthand(self):
        self.assertEqual(cu.source_repo({"url": "git@github.com:o/r.git"}), "o/r")
        self.assertEqual(cu.source_repo({"url": "ssh://git@github.com/o/r"}), "o/r")
        self.assertEqual(cu.source_repo({"source": "git-subdir", "url": "o/r"}), "o/r")

    def test_what_names_no_github_repo_is_refused(self):
        for src in ({}, {"repo": ""}, {"repo": "o/.."}, {"repo": "o/r/../../a/b"}, {"repo": "https://github.com/o/r"},
                    {"url": "https://gitlab.com/o/r"}, {"url": "https://github.com/o/r/tree"},
                    {"source": "url", "url": "o/r"}, {"url": 1}):
            with self.subTest(src), self.assertRaises(ValueError):
                cu.source_repo(src)



class RepinAuthorNameCollision(unittest.TestCase):
    """Regression: an entry's author.name equal to another plugin's name must
    not mis-target the rewrite (the real attested-reference/attested-delivery case)."""

    MP = (
        '{\n  "name": "mp",\n  "plugins": [\n'
        '    { "name": "local-ref", "source": "./plugins/local-ref",\n'
        '      "author": { "name": "attested-delivery" } },\n'
        '    { "name": "attested-delivery",\n'
        '      "source": { "source": "git-subdir", "url": "https://github.com/o/r.git",\n'
        '        "path": ".", "ref": "v0.1.0", "sha": "%s" },\n'
        '      "author": { "name": "attested-delivery" } }\n'
        '  ]\n}\n'
    ) % ("a" * 40)

    def test_targets_correct_entry(self):
        new = "b" * 40
        out = cu.repin_text(self.MP, "attested-delivery", "a" * 40, new, "v0.1.1")
        import json as _j
        plugins = _j.loads(out)["plugins"]
        ext = [p for p in plugins if isinstance(p.get("source"), dict)][0]
        loc = [p for p in plugins if not isinstance(p.get("source"), dict)][0]
        self.assertEqual(ext["source"]["sha"], new)
        self.assertEqual(ext["source"]["ref"], "v0.1.1")
        self.assertEqual(loc["source"], "./plugins/local-ref")  # untouched

    def test_missing_plugin_raises(self):
        with self.assertRaises(ValueError):
            cu.repin_text(self.MP, "nope", "a" * 40, "b" * 40, "v0.1.1")



class SummarizeVerify(unittest.TestCase):
    JSON = (
        '[{"verificationResult": {"statement": {"predicateType": "https://slsa.dev/provenance/v1"},'
        ' "signature": {"certificate": {"buildSignerURI": "https://github.com/o/r/.github/workflows/a.yml@refs/tags/v1",'
        ' "issuer": "https://token.actions.githubusercontent.com"}}}}]'
    )

    def test_distills_signer_and_predicate(self):
        out = cu._summarize_verify(self.JSON)
        self.assertIn("https://slsa.dev/provenance/v1", out)
        self.assertIn("a.yml@refs/tags/v1", out)
        self.assertIn("token.actions.githubusercontent.com", out)

    def test_non_json_falls_back_to_raw(self):
        self.assertEqual(cu._summarize_verify("plain text"), "plain text")

    def test_empty_list_falls_back_to_raw(self):
        self.assertEqual(cu._summarize_verify("[]"), "[]")

    def test_unexpected_shape_falls_back(self):
        self.assertEqual(cu._summarize_verify('{"a": 1}'), '{"a": 1}')

    def test_skips_non_dict_records(self):
        # a list with a non-dict record must not crash; falls back when no blocks
        self.assertEqual(cu._summarize_verify('[1, 2]'), '[1, 2]')

    def test_malformed_nested_falls_back(self):
        # verificationResult (or signature/statement) being a non-dict must not crash
        for raw in ('[{"verificationResult": "x"}]',
                    '[{"verificationResult": {"signature": "x", "statement": 3}}]'):
            self.assertEqual(cu._summarize_verify(raw), raw)


if __name__ == "__main__":
    unittest.main()
