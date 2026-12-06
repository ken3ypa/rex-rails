#!/usr/bin/env python3
"""Verify rex-rails against real Rex binary and Lua unit/integration tests."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_REX_PATHS = [
    os.environ.get("REX_BIN"),
    shutil.which("rex"),
    "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex",
]


def find_rex() -> str:
    for candidate in DEFAULT_REX_PATHS:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    raise SystemExit("ERROR: Could not find `rex` binary. Set REX_BIN=/path/to/rex.")


def run_check(rex_bin: str, lua_source: str) -> dict:
    with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as tf:
        tf.write(lua_source)
        path = tf.name
    try:
        proc = subprocess.run(
            [rex_bin, "config", "check", path, "--json"],
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            raise AssertionError(
                f"rex config check failed (exit {proc.returncode}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}"
            )
        return json.loads(proc.stdout)
    finally:
        os.unlink(path)


def preamble() -> str:
    lua_dir = str(REPO_ROOT / "lua")
    return f"package.path = {json.dumps(lua_dir + '/?.lua;' + lua_dir + '/?/init.lua;')} .. package.path\n"


def test_rex_action_registration(rex_bin: str) -> None:
    src = preamble() + """
require("rex-rails").setup({
  editor = "nvim",
  keybindings = {
    rails_schema = "ctrl+b>r>s",
    rails_rspec_related = "ctrl+b>r>t",
  },
})
"""
    report = run_check(rex_bin, src)
    assert report["diagnostics"] == [], f"Unexpected diagnostics: {report['diagnostics']}"
    actions = {a["name"] for a in report["actions"]}
    expected = {
        "rails_schema",
        "rails_schema_columns",
        "rails_rspec_related",
        "rails_rspec_file",
        "rails_rspec_failed",
        "rails_related",
        "rails_migrations",
        "rails_gem_source",
        "rails_routes",
        "rails_run",
    }
    assert expected.issubset(actions), f"Missing actions: {expected - actions}"
    assert report["bindings"] == 2
    print("[PASS] all 10 rex-rails actions + keybindings verified via rex config check (0 diagnostics)")


def test_parsers_with_fixtures(rex_bin: str) -> None:
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        (root / "Gemfile").write_text('source "https://rubygems.org"\ngem "rails"\n')
        (root / "Gemfile.lock").write_text(
            "GEM\n  remote: https://rubygems.org/\n  specs:\n"
            "    activesupport (7.1.3)\n      concurrent-ruby (~> 1.0)\n"
            "    rails (7.1.3)\n      activesupport (= 7.1.3)\n"
            "    rspec-rails (6.1.2)\n"
            "\nPLATFORMS\n  ruby\n"
        )
        (root / "config").mkdir()
        (root / "config/application.rb").write_text("# app\n")
        (root / "db/migrate").mkdir(parents=True)
        (root / "db/migrate/20260101000000_create_users.rb").write_text(
            "class CreateUsers < ActiveRecord::Migration[7.1]\n  def change\n    create_table :users do |t|\n    end\n  end\nend\n"
        )
        (root / "db/migrate/20260102000000_create_orders.rb").write_text(
            "class CreateOrders < ActiveRecord::Migration[7.1]\n  def change\n    create_table :orders do |t|\n    end\n  end\nend\n"
        )
        (root / "db/schema.rb").write_text(
            'ActiveRecord::Schema[7.1].define(version: 2026_01_01_000000) do\n'
            '  create_table "users", comment: "ユーザー", force: :cascade do |t|\n'
            '    t.string "email", null: false, comment: "メールアドレス"\n'
            '    t.integer "role", default: 0, null: false\n'
            '    t.index ["email"], name: "idx_users_email", unique: true\n'
            '  end\n'
            '  create_table "orders", force: :cascade do |t|\n'
            '    t.bigint "user_id", null: false\n'
            '  end\n'
            '  add_foreign_key "orders", "users"\n'
            'end\n'
        )
        (root / "db/structure.sql").write_text(
            "CREATE TABLE `orders` (\n"
            "  `id` bigint NOT NULL AUTO_INCREMENT,\n"
            "  `user_id` bigint NOT NULL COMMENT 'ユーザーID',\n"
            "  `total` int NOT NULL DEFAULT '0',\n"
            "  PRIMARY KEY (`id`),\n"
            "  KEY `idx_orders_user_id` (`user_id`),\n"
            "  CONSTRAINT `fk_orders_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)\n"
            ") ENGINE=InnoDB COMMENT='注文';\n"
            "CREATE TABLE public.invoices (\n"
            "  id bigint NOT NULL,\n"
            "  user_id bigint NOT NULL\n"
            ");\n"
            "ALTER TABLE ONLY public.invoices\n"
            "    ADD CONSTRAINT fk_invoices_user FOREIGN KEY (user_id) REFERENCES public.orders(id);\n"
            "COMMENT ON TABLE public.invoices IS '請求書';\n"
        )

        src = preamble() + f"""
local schema = require("rex-rails.schema")
local model = require("rex-rails.model")
local routes = require("rex-rails.routes")
local gems = require("rex-rails.gems")
local migrations = require("rex-rails.migrations")
local rspec = require("rex-rails.rspec")
local project = require("rex-rails.project")

local root = {json.dumps(str(root))}
assert(project.find_rails_root(root .. "/db") == root)

-- schema.rb (implicit PK + FK + reverse refs)
local rb_tables, rb_err = schema.parse_schema_rb(root .. "/db/schema.rb")
assert(rb_tables and #rb_tables == 2, tostring(rb_err))
local rb_by = {{}}
for i = 1, #rb_tables do rb_by[rb_tables[i].name] = rb_tables[i] end
assert(rb_by.users.comment == "ユーザー")
assert(#rb_by.users.columns == 3)
assert(rb_by.users.columns[2].nullable == false)
assert(rb_by.users.columns[2].comment == "メールアドレス")
assert(#rb_by.users.indexes == 1 and rb_by.users.indexes[1].unique == true)
assert(#rb_by.users.referenced_by == 1 and rb_by.users.referenced_by[1].from_table == "orders")

-- structure.sql (MySQL + Postgres ALTER TABLE & COMMENT ON)
local sql_tables, sql_err = schema.parse_structure_sql(root .. "/db/structure.sql")
assert(sql_tables and #sql_tables == 2, tostring(sql_err))
local sql_by = {{}}
for i = 1, #sql_tables do sql_by[sql_tables[i].name] = sql_tables[i] end
assert(sql_by.orders.comment == "注文")
assert(sql_by.invoices.comment == "請求書")
assert(#sql_by.invoices.foreign_keys == 1 and sql_by.invoices.foreign_keys[1].to_table == "orders")

-- migrations zero-boot pending detection
local migs = migrations.list(root)
assert(#migs == 2 and migs[1].pending == true and migs[2].pending == false)

-- Gemfile.lock
local glist, gerr = gems.parse_gemfile_lock(root)
assert(glist and #glist == 3, tostring(gerr))

-- RSpec mapping
local c2 = rspec.spec_candidates_for_file("app/controllers/api/orders_controller.rb")
assert(c2[1] == "spec/controllers/api/orders_controller_spec.rb")
assert(c2[2] == "spec/requests/api/orders_spec.rb")
"""
        report = run_check(rex_bin, src)
        assert report["diagnostics"] == [], f"Unexpected diagnostics: {report['diagnostics']}"
        print("[PASS] schema.rb, structure.sql (MySQL & Postgres), migrations, Gemfile.lock, and RSpec mapping verified")


def test_real_local_rails_projects(rex_bin: str) -> None:
    env_paths = os.environ.get("REX_RAILS_TEST_PROJECTS", "")
    real_cases = [p.strip() for p in env_paths.split(":") if p.strip()]
    for path in real_cases:
        if not os.path.isdir(path):
            continue
        src = preamble() + f"""
local schema = require("rex-rails.schema")
local gems = require("rex-rails.gems")
local t0 = os.clock()
local tables, src_path, err = schema.load({json.dumps(path)})
local elapsed_ms = math.floor((os.clock() - t0) * 1000)
assert(tables and #tables > 0, "failed to parse " .. {json.dumps(path)} .. ": " .. tostring(err))
local glist, gerr = gems.parse_gemfile_lock({json.dumps(path)})
assert(glist and #glist > 0, "failed to parse Gemfile.lock: " .. tostring(gerr))
local md = schema.format_markdown(tables[1])
assert(#md > 20)
io.stderr:write(string.format("  [REAL] %d tables, %d gems parsed in %dms (%s)\\n", #tables, #glist, elapsed_ms, src_path))
"""
        with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as tf:
            tf.write(src)
            tmp_lua = tf.name
        try:
            proc = subprocess.run([rex_bin, "config", "check", tmp_lua, "--json"], capture_output=True, text=True)
            assert proc.returncode == 0, proc.stderr
            if proc.stderr.strip():
                print(proc.stderr.strip())
            d = json.loads(proc.stdout)
            assert d["diagnostics"] == [], f"Diagnostics: {d['diagnostics']}"
        finally:
            os.unlink(tmp_lua)


def main() -> int:
    rex_bin = find_rex()
    print(f"Using Rex binary: {rex_bin}")
    test_rex_action_registration(rex_bin)
    test_parsers_with_fixtures(rex_bin)
    test_real_local_rails_projects(rex_bin)
    print("\nALL REX-RAILS TESTS PASSED.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
