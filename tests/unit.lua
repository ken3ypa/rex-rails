-- Standalone Lua 5.1 unit tests for rex-rails (no Rex binary required; runs in CI).
package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path

local gems = require("rex-rails.gems")
local migrations = require("rex-rails.migrations")
local project = require("rex-rails.project")
local related = require("rex-rails.related")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")

local function ok_exec(cmd)
  local r = os.execute(cmd)
  assert(r == 0 or r == true, "command failed: " .. cmd)
end

-- Helper to create a temporary fixture directory
local tmp_base = os.tmpname()
os.remove(tmp_base)
ok_exec("mkdir -p "
  .. tmp_base .. "/config "
  .. tmp_base .. "/db/migrate "
  .. tmp_base .. "/app/models/admin/billing "
  .. tmp_base .. "/app/controllers/api "
  .. tmp_base .. "/app/views/orders "
  .. tmp_base .. "/spec/models "
  .. tmp_base .. "/spec/requests/api "
  .. tmp_base .. "/spec/system "
  .. tmp_base .. "/spec/factories "
  .. tmp_base .. "/packs/payments/app/controllers "
  .. tmp_base .. "/packs/payments/spec/requests")

local function write_file(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

write_file(tmp_base .. "/Gemfile", 'source "https://rubygems.org"\ngem "rails"\n')
write_file(tmp_base .. "/config/application.rb", "# Rails app\n")
write_file(tmp_base .. "/app/models/user.rb", "class User < ApplicationRecord; end\n")
write_file(tmp_base .. "/app/models/person.rb", "class Person < ApplicationRecord; end\n")
write_file(tmp_base .. "/app/models/admin/billing/invoice.rb", "module Admin::Billing; class Invoice < ApplicationRecord; end; end\n")
write_file(tmp_base .. "/app/models/order.rb", "class Order < ApplicationRecord; end\n")
write_file(tmp_base .. "/app/controllers/orders_controller.rb", "class OrdersController < ApplicationController; end\n")
write_file(tmp_base .. "/app/controllers/api/orders_controller.rb", "class Api::OrdersController < ApplicationController; end\n")
write_file(tmp_base .. "/spec/models/order_spec.rb", "# spec\n")
write_file(tmp_base .. "/spec/requests/orders_spec.rb", "# spec\n")
write_file(tmp_base .. "/spec/requests/api/orders_spec.rb", "# spec\n")
write_file(tmp_base .. "/spec/system/orders_spec.rb", "# spec\n")
write_file(tmp_base .. "/spec/factories/orders.rb", "# factory\n")
write_file(tmp_base .. "/packs/payments/spec/requests/charges_spec.rb", "# pack spec\n")

write_file(tmp_base .. "/Gemfile.lock", table.concat({
  "GEM",
  "  remote: https://rubygems.org/",
  "  specs:",
  "    activesupport (7.1.3)",
  "      concurrent-ruby (~> 1.0)",
  "    rails (7.1.3)",
  "    rspec-rails (6.1.2)",
  "",
  "PLATFORMS",
  "  ruby",
  "",
}, "\n"))

write_file(tmp_base .. "/db/schema.rb", table.concat({
  'ActiveRecord::Schema[7.1].define(version: 2026_01_02_000000) do',
  '  create_table "users", comment: "Users | primary", force: :cascade do |t|',
  '    t.string "email", null: false, comment: "Email \\"main\\""',
  '    t.integer "role", default: 0, null: false',
  '    t.datetime "created_at", default: -> { "CURRENT_TIMESTAMP" }, null: false',
  '    t.index ["email"], name: "idx_users_email", unique: true',
  '  end',
  '  create_table "orders", id: :uuid, force: :cascade do |t|',
  '    t.bigint "user_id", null: false',
  '    t.integer "total", default: 0',
  '  end',
  '  create_table "memberships", id: false, force: :cascade do |t|',
  '    t.bigint "user_id", null: false',
  '  end',
  '  add_index "orders", ["user_id"], name: "idx_orders_user_id"',
  '  add_foreign_key "orders", "users"',
  'end',
  '',
}, "\n"))

write_file(tmp_base .. "/db/queue_schema.rb", table.concat({
  'ActiveRecord::Schema[7.1].define(version: 1) do',
  '  create_table "solid_queue_jobs", force: :cascade do |t|',
  '    t.string "queue_name", null: false',
  '  end',
  'end',
  '',
}, "\n"))

write_file(tmp_base .. "/db/structure.sql", table.concat({
  "CREATE TABLE `orders` (",
  "  `id` bigint NOT NULL AUTO_INCREMENT,",
  "  `user_id` bigint NOT NULL COMMENT 'Owner''s user ID',",
  "  `title` varchar(255) DEFAULT NULL,",
  "  `total` int NOT NULL DEFAULT '0',",
  "  PRIMARY KEY (`id`),",
  "  UNIQUE KEY `idx_orders_user_id` (`user_id`),",
  "  FULLTEXT KEY `idx_orders_title` (`title`),",
  "  CONSTRAINT `fk_orders_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)",
  ") ENGINE=InnoDB COMMENT='Orders'' table';",
  "",
  "CREATE TABLE public.users (",
  "  id bigint NOT NULL,",
  "  email character varying(255) NOT NULL",
  ");",
  "",
  "CREATE TABLE public.invoices (",
  "  id bigint NOT NULL,",
  "  user_id bigint NOT NULL,",
  "  amount numeric(10,2) NOT NULL DEFAULT 0,",
  "  created_at timestamp without time zone NOT NULL",
  ");",
  "ALTER TABLE ONLY public.invoices",
  "    ADD CONSTRAINT invoices_pkey PRIMARY KEY (id);",
  "ALTER TABLE ONLY public.invoices",
  "    ADD CONSTRAINT fk_rails_invoices_user FOREIGN KEY (user_id) REFERENCES public.users(id);",
  "CREATE UNIQUE INDEX idx_invoices_id ON public.invoices USING btree (id);",
  "CREATE INDEX idx_users_lower_email ON public.users USING btree (lower(email));",
  "COMMENT ON TABLE public.invoices IS '請求書';",
  "COMMENT ON COLUMN public.invoices.amount IS '請求金額';",
  "INSERT INTO \"schema_migrations\" (version) VALUES",
  "('20260101000000'),",
  "('20260102000000');",
  "",
}, "\n"))

write_file(tmp_base .. "/db/migrate/20260101000000_create_users.rb", "class CreateUsers < ActiveRecord::Migration[7.1]\n  def change\n    create_table :users do |t|\n    end\n  end\nend\n")
write_file(tmp_base .. "/db/migrate/20260102000000_create_orders.rb", "class CreateOrders < ActiveRecord::Migration[7.1]\n  def change\n    create_table :orders do |t|\n      t.references :user\n    end\n  end\nend\n")
write_file(tmp_base .. "/db/migrate/20260103000000_add_status_to_orders.rb", "class AddStatusToOrders < ActiveRecord::Migration[7.1]\n  def change\n    add_column :orders, :status, :integer\n  end\nend\n")

-- 1. Project root detection, normalize_pwd, singularize/pluralize, multi-level model lookup
assert(project.find_rails_root(tmp_base .. "/app/models") == tmp_base)
assert(project.normalize_pwd("file://localhost/tmp/my%20rails%20app") == "/tmp/my rails app")
assert(project.singularize("people") == "person")
assert(project.singularize("order_statuses") == "order_status")
assert(project.singularize("batches") == "batch")
assert(project.singularize("categories") == "category")
assert(project.pluralize("person") == "people")
assert(project.pluralize("category") == "categories")
assert(project.pluralize("status") == "statuses")

local models = project.model_candidates(tmp_base, "users")
assert(#models == 1 and models[1] == tmp_base .. "/app/models/user.rb")
local people_models = project.model_candidates(tmp_base, "people")
assert(#people_models == 1 and people_models[1] == tmp_base .. "/app/models/person.rb")
local deep_models = project.model_candidates(tmp_base, "admin_billing_invoices")
assert(#deep_models == 1 and deep_models[1] == tmp_base .. "/app/models/admin/billing/invoice.rb")

-- 2. schema.rb parser (implicit PK, id: false, lambda default, escaped quotes, add_index, add_foreign_key, reverse refs)
local rb_tables, rb_err = schema.parse_schema_rb(tmp_base .. "/db/schema.rb")
assert(rb_tables and #rb_tables == 3, tostring(rb_err))
local rb_by = {}
for i = 1, #rb_tables do rb_by[rb_tables[i].name] = rb_tables[i] end

-- users: implicit id + email + role + created_at = 4 columns
assert(rb_by.users.comment == "Users | primary")
assert(#rb_by.users.columns == 4)
assert(rb_by.users.columns[1].name == "id" and rb_by.users.columns[1].primary_key == true)
assert(rb_by.users.columns[2].name == "email" and rb_by.users.columns[2].comment == 'Email "main"')
assert(rb_by.users.columns[4].default == '-> { "CURRENT_TIMESTAMP" }')
assert(#rb_by.users.indexes == 1 and rb_by.users.indexes[1].unique == true)
-- reverse FK populated on users
assert(#rb_by.users.referenced_by == 1 and rb_by.users.referenced_by[1].from_table == "orders" and rb_by.users.referenced_by[1].column == "user_id")

-- orders: uuid PK + user_id + total; standalone add_index + inferred FK column
assert(rb_by.orders.columns[1].name == "id" and rb_by.orders.columns[1].type == "uuid")
assert(#rb_by.orders.indexes == 1 and rb_by.orders.indexes[1].name == "idx_orders_user_id")
assert(#rb_by.orders.foreign_keys == 1 and rb_by.orders.foreign_keys[1].to_table == "users" and rb_by.orders.foreign_keys[1].column == "user_id")

-- memberships: id: false -> no implicit id
assert(#rb_by.memberships.columns == 1 and rb_by.memberships.columns[1].name == "user_id")

-- Markdown escapes `|` and includes Referenced By + relations helper
local md_users = schema.format_markdown(rb_by.users)
assert(md_users:find("Users | primary", 1, true))
assert(md_users:find("### Referenced By", 1, true) and md_users:find("`orders.user_id`", 1, true))
local md_rel = schema.format_markdown_with_relations(rb_by.orders, rb_by)
assert(md_rel:find("## Table `orders`", 1, true) and md_rel:find("## Table `users`", 1, true))

-- Multi-DB source discovery + cross-table column search
local sources = schema.list_sources(tmp_base)
assert(#sources >= 3)
local all_cols = schema.search_columns(rb_tables)
assert(#all_cols == 8)

-- 3. structure.sql parser (MySQL FULLTEXT KEY + escaped quotes, Postgres ALTER TABLE PK/FK + COMMENT ON + expression index)
local sql_tables, sql_err = schema.parse_structure_sql(tmp_base .. "/db/structure.sql")
assert(sql_tables and #sql_tables == 3, tostring(sql_err))
local sql_by = {}
for i = 1, #sql_tables do sql_by[sql_tables[i].name] = sql_tables[i] end

-- MySQL orders: FULLTEXT KEY parsed as index (not a fake column!)
assert(sql_by.orders.comment == "Orders' table")
assert(#sql_by.orders.columns == 4)
assert(sql_by.orders.columns[2].comment == "Owner's user ID")
assert(#sql_by.orders.indexes == 3)
assert(#sql_by.orders.foreign_keys == 1 and sql_by.orders.foreign_keys[1].to_table == "users")

-- Postgres invoices: multi-line ALTER TABLE PK + FK + COMMENT ON TABLE/COLUMN
assert(sql_by.invoices.comment == "請求書")
assert(#sql_by.invoices.columns == 4)
assert(sql_by.invoices.columns[3].comment == "請求金額")
assert(#sql_by.invoices.indexes == 2)
assert(#sql_by.invoices.foreign_keys == 1 and sql_by.invoices.foreign_keys[1].to_table == "users" and sql_by.invoices.foreign_keys[1].column == "user_id")

-- Postgres users: expression index lower(email) + reverse refs from both orders and invoices
assert(#sql_by.users.indexes == 1 and sql_by.users.indexes[1].columns[1] == "lower(email)")
assert(#sql_by.users.referenced_by == 2)

-- 4. Gemfile.lock parser
local glist, gerr = gems.parse_gemfile_lock(tmp_base)
assert(glist and #glist == 3, tostring(gerr))
assert(glist[1].name == "activesupport" and glist[2].name == "rails" and glist[3].name == "rspec-rails")

-- 5. RSpec candidate mapping (models, controllers, views, factories, Packwerk packs)
local c1 = rspec.spec_candidates_for_file("app/models/order.rb")
assert(c1[1] == "spec/models/order_spec.rb")
local c2 = rspec.spec_candidates_for_file("app/controllers/api/orders_controller.rb")
assert(c2[1] == "spec/controllers/api/orders_controller_spec.rb")
assert(c2[2] == "spec/requests/api/orders_spec.rb")
assert(c2[4] == "spec/system/api/orders_spec.rb")
local c3 = rspec.spec_candidates_for_file("lib/billing/calculator.rb")
assert(c3[1] == "spec/lib/billing/calculator_spec.rb")
local c4 = rspec.spec_candidates_for_file("spec/factories/orders.rb")
assert(c4[1] == "spec/models/order_spec.rb")
local c5 = rspec.spec_candidates_for_file("app/views/orders/index.html.erb")
assert(c5[1] == "spec/views/orders/index.html.erb_spec.rb" and c5[2] == "spec/requests/orders_spec.rb")
local c6 = rspec.spec_candidates_for_file("packs/payments/app/controllers/charges_controller.rb")
assert(c6[1] == "packs/payments/spec/controllers/charges_controller_spec.rb")
assert(c6[2] == "packs/payments/spec/requests/charges_spec.rb")

-- 6. Migrations module (pending detection + find_for_table)
local migs = migrations.list(tmp_base)
assert(#migs == 3)
assert(migs[1].version == "20260103000000" and migs[1].pending == true)
assert(migs[2].version == "20260102000000" and migs[2].pending == false)
assert(migs[3].version == "20260101000000" and migs[3].pending == false)

local order_migs = migrations.find_for_table(tmp_base, "orders")
assert(#order_migs == 2 and order_migs[1].version == "20260103000000" and order_migs[1].line == 3)

-- Verify structure.sql schema_migrations parsing too
write_file(tmp_base .. "/config/application.rb", "config.active_record.schema_format = :sql\n")
local applied_sql = migrations.read_applied_versions(tmp_base)
assert(applied_sql.mode == "set" and applied_sql.versions["20260101000000"] == true and not applied_sql.versions["20260103000000"])
local migs_sql = migrations.list(tmp_base)
assert(migs_sql[1].pending == true and migs_sql[2].pending == false)

-- 7. Related files navigator
local rels, rel_tbl = related.find_related(tmp_base, "app/models/order.rb")
assert(rel_tbl == "orders")
local rel_set = {}
for i = 1, #rels do rel_set[rels[i].rel_path] = rels[i].kind end
assert(rel_set["app/controllers/orders_controller.rb"] == "Controller")
assert(rel_set["spec/models/order_spec.rb"])
assert(rel_set["spec/requests/orders_spec.rb"] == "Request Spec")
assert(rel_set["spec/factories/orders.rb"] == "Factory")

-- 8. Runner editor command parsing (including arguments like `code --wait` and `nvim -u NONE`)
local p_code = runner.parse_editor_command("code --wait")
assert(p_code.bin == "code" and p_code.base == "code" and p_code.is_gui == true and p_code.args[1] == "--wait")
local cmd_code, is_gui_code = runner.build_open_command({ editor = "code --wait", file = "/tmp/a.rb", line = 42 })
assert(is_gui_code == true and cmd_code:find("'-g'", 1, true) == nil and cmd_code:find("-g '/tmp/a.rb:42'", 1, true))
local cmd_nvim, is_gui_nvim = runner.build_open_command({ editor = "nvim -u NONE", file = "/tmp/a b.rb", line = 10 })
assert(is_gui_nvim == false and cmd_nvim == "'nvim' '-u' 'NONE' +10 '/tmp/a b.rb'")

-- 9. setup() registers all 9 actions and keybindings with stubbed rex global
local actions, bindings = {}, {}
rex = {
  action = function(spec)
    assert(type(spec.keywords) == "string", "keywords must be a string")
    actions[spec.name] = spec
  end,
  bind = function(k, a) bindings[k] = a end,
}
require("rex-rails").setup({
  keybindings = { rails_schema = "ctrl+b>r>s" },
})
for _, name in ipairs({
  "rails_schema",
  "rails_schema_columns",
  "rails_rspec_related",
  "rails_rspec_file",
  "rails_rspec_failed",
  "rails_related",
  "rails_migrations",
  "rails_gem_source",
  "rails_run",
}) do
  assert(actions[name], "missing action: " .. name)
end
assert(bindings["ctrl+b>r>s"] == "rails_schema")

-- 10. project.current_rails_root(ctx): ancestors cwd & sibling terminal fallback in same window
do
  -- 10a. ancestors[1].cwd fallback when foreground/child are absent
  rex = {
    block = {
      call = function(_, method, _)
        if method == "process" then
          return { ancestors = { { cwd = tmp_base .. "/app/models" } } }, nil
        end
        return nil, "no pwd"
      end,
    },
  }
  local root_anc, cwd_anc, err_anc = project.current_rails_root({ block_id = "b1" })
  assert(root_anc == tmp_base and cwd_anc == tmp_base .. "/app/models" and err_anc == nil, tostring(err_anc))

  -- 10b. sibling terminal fallback when focused pane is outside Rails (e.g. frex Files / gem dir)
  local proc_by_block = {
    focused = { foreground = { cwd = "/tmp" } },
    other_win = { foreground = { cwd = tmp_base } },
    sibling_rails = { foreground = { cwd = tmp_base .. "/spec" } },
  }
  rex = {
    block = {
      call = function(_, method, args)
        if method == "process" then
          local key = (args and args.block_id) or "focused"
          return proc_by_block[key], nil
        end
        return nil, nil
      end,
    },
    session = {
      list_blocks = function()
        return {
          blocks = {
            { block_id = "focused", window_id = "w1", placement = "placed", creator_name = "com.superlogical.terminal", label = "Files" },
            { block_id = "other_win", window_id = "w2", placement = "placed", creator_name = "com.superlogical.terminal", label = "shell" },
            { block_id = "sibling_rails", window_id = "w1", placement = "placed", creator_name = "com.superlogical.terminal", label = "shell" },
          },
        }
      end,
    },
  }
  local root_sib, cwd_sib, err_sib = project.current_rails_root({ block_id = "focused" })
  assert(root_sib == tmp_base and cwd_sib == tmp_base .. "/spec" and err_sib == nil, tostring(err_sib))

  -- 10c. does not leak across windows when no Rails terminal exists in w1
  proc_by_block.sibling_rails = { foreground = { cwd = "/var" } }
  local root_none, _, err_none = project.current_rails_root({ block_id = "focused" })
  assert(root_none == nil and err_none and err_none:find("Not inside a Rails project", 1, true))
end

-- 11. runner.open_split: reuse_label (rails c / bin/dev) & replace_label_prefix (rspec)
do
  local calls = {}
  local blocks = {
    { block_id = "b_main", window_id = "w1", placement = "placed", label = "shell" },
    { block_id = "b_console", window_id = "w1", placement = "placed", label = "rails c" },
    { block_id = "b_other_dev", window_id = "w2", placement = "placed", label = "bin/dev" },
    { block_id = "b_rspec_old", window_id = "w1", placement = "placed", label = "rspec: order_spec.rb" },
  }
  local split_ok = true
  rex = {
    layout = { block = function(spec) return spec end },
    call = function(method, args)
      calls[#calls + 1] = { fn = "call", method = method, args = args }
      return {}, nil
    end,
    session = {
      list_blocks = function() return { blocks = blocks } end,
      focus_block = function(args)
        calls[#calls + 1] = { fn = "focus_block", args = args }
        return { focused = args.block_id }, nil
      end,
      new_split = function(args)
        calls[#calls + 1] = { fn = "new_split", args = args }
        if not split_ok then
          return nil, "split failed"
        end
        return { block_id = "b_new" }, nil
      end,
    },
  }

  -- 11a. reuse_label focuses existing "rails c" in w1 without creating a split
  runner.open_split({ block_id = "b_main", session_id = "s1" }, {
    cwd = tmp_base,
    cmd = "bin/rails console",
    label = "rails c",
    reuse_label = true,
  })
  assert(#calls == 1 and calls[1].fn == "focus_block" and calls[1].args.block_id == "b_console")

  -- 11b. reuse_label ignores "bin/dev" in another window (w2) and creates a new split in w1
  calls = {}
  runner.open_split({ block_id = "b_main", session_id = "s1" }, {
    cwd = tmp_base,
    cmd = "bin/dev",
    label = "bin/dev",
    reuse_label = true,
  })
  assert(#calls == 1 and calls[1].fn == "new_split" and calls[1].args.anchor_id == "b_main")

  -- 11c. replace_label_prefix anchors to old rspec pane and closes it after new_split succeeds
  calls = {}
  runner.open_split({ block_id = "b_main", session_id = "s1" }, {
    cwd = tmp_base,
    cmd = "bundle exec rspec spec/models/user_spec.rb",
    label = "rspec: user_spec.rb",
    keep_open = true,
    replace_label_prefix = "rspec",
  })
  assert(#calls == 2)
  assert(calls[1].fn == "new_split" and calls[1].args.anchor_id == "b_rspec_old")
  assert(calls[2].fn == "call" and calls[2].method == "block.close" and calls[2].args.block_id == "b_rspec_old" and calls[2].args.session_id == "s1")

  -- 11d. if new_split fails, old rspec pane is NOT closed
  calls = {}
  split_ok = false
  local fail_res, fail_err = runner.open_split({ block_id = "b_main", session_id = "s1" }, {
    cwd = tmp_base,
    cmd = "bundle exec rspec",
    label = "rspec (1)",
    replace_label_prefix = "rspec",
  })
  assert(fail_res == nil and fail_err == "split failed")
  assert(#calls == 1 and calls[1].fn == "new_split")
end

-- 12. runner.open_file: frex Viewer integration and fallbacks
do
  local exec_calls, split_calls, focus_calls = {}, {}, {}
  local exec_ok = true
  rex = {
    layout = { block = function(spec) return spec end },
    -- Mirror real Rex runtime where `rex.exec` is a callable table (`__call` metamethod).
    exec = setmetatable({}, {
      __call = function(_, argv, opts)
        exec_calls[#exec_calls + 1] = { argv = argv, opts = opts }
        return { ok = exec_ok, stdout = "", stderr = "" }, nil
      end,
    }),
    session = {
      list_blocks = function()
        return {
          blocks = {
            { block_id = "b_main", window_id = "w1", placement = "placed", label = "shell" },
            { block_id = "b_viewer", window_id = "w1", placement = "placed", label = "Viewer" },
          },
        }
      end,
      focus_block = function(args)
        focus_calls[#focus_calls + 1] = args.block_id
        return { focused = args.block_id }, nil
      end,
      new_split = function(args)
        split_calls[#split_calls + 1] = args
        return { block_id = "b_split" }, nil
      end,
    },
  }

  -- 12a. opens regular file in frex Viewer when present in the same tab
  local res_v = runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/app/models/order.rb",
    line = 12,
    editor = "nvim",
  })
  assert(res_v and res_v.frex_viewer == true and res_v.block_id == "b_viewer")
  assert(#exec_calls == 1 and exec_calls[1].argv[1] == "python3" and exec_calls[1].argv[4] == "b_viewer" and exec_calls[1].argv[7] == "12")
  assert(#focus_calls == 1 and focus_calls[1] == "b_viewer")
  assert(#split_calls == 0)

  -- 12b. mode = "leaf" bypasses frex Viewer and opens a leaf split
  exec_calls, split_calls, focus_calls = {}, {}, {}
  runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/db/schema.rb",
    mode = "leaf",
    editor = "nvim",
  })
  assert(#exec_calls == 0 and #split_calls == 1)

  -- 12c. frex_viewer = false disables Viewer integration
  exec_calls, split_calls, focus_calls = {}, {}, {}
  runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/app/models/order.rb",
    editor = "nvim",
    frex_viewer = false,
  })
  assert(#exec_calls == 0 and #split_calls == 1)

  -- 12d. when Viewer delivery fails (e.g. dead socket or directory), falls back to editor split
  exec_calls, split_calls, focus_calls = {}, {}, {}
  exec_ok = false
  runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/app/models/order.rb",
    editor = "nvim",
  })
  assert(#exec_calls == 1 and #focus_calls == 0 and #split_calls == 1)
end

ok_exec("rm -rf " .. tmp_base)
print("ALL REX-RAILS LUA 5.1 UNIT TESTS PASSED.")
