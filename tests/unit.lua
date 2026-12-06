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

local function run_all_tests()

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
  "rails_routes",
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
  local root_sib, cwd_sib, err_sib, sib_flag = project.current_rails_root({ block_id = "focused" })
  assert(root_sib == tmp_base and cwd_sib == tmp_base .. "/spec" and err_sib == nil and sib_flag == true, tostring(err_sib))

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

  exec_calls, split_calls, focus_calls = {}, {}, {}
  exec_ok = false
  runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/app/models/order.rb",
    editor = "nvim",
  })
  assert(#exec_calls == 1 and #focus_calls == 0 and #split_calls == 1)

  exec_calls, split_calls, focus_calls = {}, {}, {}
  runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/app/models/order.rb",
    editor = "nvim",
  })
  assert(#exec_calls == 0 and #split_calls == 1)

  runner.clear_viewer_cache()
  exec_calls, split_calls, focus_calls = {}, {}, {}
  exec_ok = true
  rex.session.list_blocks = function()
    return {
      blocks = {
        { block_id = "b_main", window_id = "w1", placement = "placed", creator_name = "com.superlogical.terminal", label = "shell" },
        { block_id = "b_browser", window_id = "w1", placement = "placed", creator_name = "com.superlogical.browser", label = "Viewer" },
      },
    }
  end
  runner.open_file({ block_id = "b_main" }, {
    cwd = tmp_base,
    file = tmp_base .. "/app/models/order.rb",
    editor = "nvim",
  })
  assert(#exec_calls == 0 and #split_calls == 1)
end

do
  local adv_rb = tmp_base .. "/db/adv_schema.rb"
  write_file(adv_rb, table.concat({
    'ActiveRecord::Schema[7.2].define(version: 2026_02_01_000000) do',
    '  create_table "tenant_items",',
    '    primary_key: ["tenant_id", "item_id"],',
    '    comment: "Composite PK table",',
    '    force: :cascade do |t|',
    '    t.bigint "tenant_id", null: false',
    '    t.bigint "item_id", null: false',
    '    t.string "payload",',
    '      default: -> { "\'{default}\'" },',
    '      comment: "JSON payload"',
    '    t.timestamps null: false',
    '  end',
    'end',
    '',
  }, "\n"))
  local adv_tables, adv_err = schema.parse_schema_rb(adv_rb)
  assert(adv_tables and #adv_tables == 1, tostring(adv_err))
  local ti = adv_tables[1]
  assert(ti.name == "tenant_items" and ti.comment == "Composite PK table" and ti.line == 2)
  assert(#ti.columns == 5)
  assert(ti.columns[1].name == "tenant_id" and ti.columns[1].primary_key == true)
  assert(ti.columns[2].name == "item_id" and ti.columns[2].primary_key == true)
  assert(ti.columns[3].name == "payload" and ti.columns[3].default == '-> { "\'{default}\'" }' and ti.columns[3].comment == "JSON payload")
  assert(ti.columns[4].name == "created_at" and ti.columns[4].nullable == false)
  assert(ti.columns[5].name == "updated_at" and ti.columns[5].nullable == false)
  assert(#ti.indexes == 1 and ti.indexes[1].name == "PRIMARY" and #ti.indexes[1].columns == 2)

  local cache_rb = tmp_base .. "/db/cache_test_schema.rb"
  local pad = string.rep("# padding line to exceed 256 bytes at head and tail\n", 10)
  write_file(cache_rb, pad .. 'create_table "widgets" do |t|\n  t.string "alpha"\nend\n' .. pad)
  schema.clear_cache()
  local t_before = assert(schema.load_file(cache_rb))
  assert(t_before[1].columns[2].name == "alpha")
  write_file(cache_rb, pad .. 'create_table "widgets" do |t|\n  t.string "bravo"\nend\n' .. pad)
  local t_after = assert(schema.load_file(cache_rb))
  assert(t_after[1].columns[2].name == "bravo")

  local adv_sql = tmp_base .. "/db/adv_structure.sql"
  write_file(adv_sql, table.concat({
    "create table public.accounts (",
    "  id bigint not null,",
    "  email character varying(255) not null,",
    "  constraint accounts_pkey primary key (id),",
    "  constraint accounts_email_uq unique (email)",
    ");",
    "create table public.ledgers (",
    "  id bigint not null,",
    "  account_id bigint not null,",
    "  code varchar(32) not null",
    ");",
    "alter table only public.ledgers",
    "  add constraint ledgers_pkey primary key (id),",
    "  add constraint fk_ledgers_account foreign key (account_id) references public.accounts(id),",
    "  add constraint ledgers_code_uq unique (code);",
    "create unique index idx_accounts_email on public.accounts (email);",
    "comment on table public.ledgers is 'Ledger entries';",
    "comment on column public.ledgers.code is 'Account code';",
    "INSERT INTO schema_migrations (version) VALUES",
    "('1'),",
    "('2');",
    "",
  }, "\n"))
  local ltables, lerr = schema.parse_structure_sql(adv_sql)
  assert(ltables and #ltables == 2, tostring(lerr))
  local lby = {}
  for i = 1, #ltables do lby[ltables[i].name] = ltables[i] end
  assert(#lby.accounts.indexes == 3)
  assert(#lby.ledgers.indexes == 2)
  assert(#lby.ledgers.foreign_keys == 1 and lby.ledgers.foreign_keys[1].to_table == "accounts")
  assert(lby.ledgers.comment == "Ledger entries")
  assert(lby.ledgers.columns[3].comment == "Account code")

  local sql_tables2 = assert(schema.parse_structure_sql(tmp_base .. "/db/structure.sql"))
  local sql_by2 = {}
  for i = 1, #sql_tables2 do sql_by2[sql_tables2[i].name] = sql_tables2[i] end
  assert(sql_by2.orders.indexes[2].name == "idx_orders_user_id")
end

do
  local mono_root = tmp_base
  rex = {
    exec = function(argv, _)
      if argv[1] == "git" and argv[2] == "rev-parse" and argv[3] == "--show-prefix" then
        return { ok = true, stdout = "apps/backend/\n", stderr = "" }, nil
      elseif argv[1] == "git" and argv[4] == "status" then
        return {
          ok = true,
          stdout = table.concat({
            " M apps/backend/app/models/order.rb",
            "R  apps/backend/app/models/old.rb -> apps/backend/app/controllers/orders_controller.rb",
            " M apps/frontend/src/app.ts",
          }, "\n") .. "\n",
          stderr = "",
        }, nil
      elseif argv[1] == "git" and argv[4] == "diff" then
        return {
          ok = true,
          stdout = "apps/backend/app/models/order.rb\napps/frontend/README.md\n",
          stderr = "",
        }, nil
      end
      return { ok = false, code = 1, stdout = "", stderr = "" }, nil
    end,
  }
  local wt_specs, wt_changed, wt_err = rspec.find_related_specs(mono_root)
  assert(wt_err == nil)
  assert(#wt_changed == 2 and wt_changed[1] == "app/models/order.rb" and wt_changed[2] == "app/controllers/orders_controller.rb")
  assert(#wt_specs >= 2)

  local br_specs, br_changed = rspec.find_branch_diff_specs(mono_root, "origin/main")
  assert(#br_changed == 1 and br_changed[1] == "app/models/order.rb")
  assert(#br_specs == 1 and br_specs[1] == "spec/models/order_spec.rb")

  local rb_changed, rb_err = rspec.find_changed_ruby_files(mono_root)
  assert(rb_err == nil and #rb_changed == 2)
end

do
  local short_dir = tmp_base .. "/short_mig"
  ok_exec("mkdir -p " .. short_dir .. "/config " .. short_dir .. "/db/migrate")
  write_file(short_dir .. "/Gemfile", 'gem "rails"\n')
  write_file(short_dir .. "/config/application.rb", "config.active_record.schema_format = :sql\n")
  write_file(short_dir .. "/db/structure.sql", "INSERT INTO schema_migrations (version) VALUES\n('1'),\n('2');\n")
  write_file(short_dir .. "/db/migrate/1_init.rb", "create_table :users\n")
  write_file(short_dir .. "/db/migrate/3_add_orders.rb", "create_table :orders\n")
  rex = nil
  local list, applied = migrations.list(short_dir)
  assert(applied.mode == "set" and applied.approximate == false)
  assert(#list == 2 and list[1].version == "3" and list[1].pending == true and list[2].version == "1" and list[2].pending == false)

  local grep_used = false
  rex = {
    exec = function(argv, _)
      if argv[1] == "find" then
        return { ok = true, stdout = short_dir .. "/db/migrate/1_init.rb\n" .. short_dir .. "/db/migrate/3_add_orders.rb\n" }, nil
      elseif argv[1] == "grep" then
        grep_used = true
        return { ok = true, stdout = "db/migrate/3_add_orders.rb\n" }, nil
      end
      return { ok = false, code = 1, stdout = "" }, nil
    end,
  }
  local hits = migrations.find_for_table(short_dir, "orders")
  assert(grep_used == true and #hits == 1 and hits[1].version == "3")
end

do
  local rr = require("rex-rails")
  local pick_log = {}
  local pick_answers = {}
  local input_answers = {}
  local split_calls = {}
  local clipboard_text = nil

  local function setup_ui_mock(p_ans, i_ans, extra_exec)
    pick_log = {}
    pick_answers = p_ans or {}
    input_answers = i_ans or {}
    split_calls = {}
    clipboard_text = nil
    local p_idx, i_idx = 0, 0
    rex = {
      layout = { block = function(spec) return spec end },
      block = {
        call = function(_, method, _)
          if method == "process" then
            return { foreground = { cwd = tmp_base } }, nil
          end
          return nil, nil
        end,
      },
      exec = function(argv, opts)
        if argv[1] == "/usr/bin/pbcopy" or argv[1] == "pbcopy" then
          clipboard_text = opts and opts.stdin or ""
          return { ok = true, stdout = "", stderr = "" }, nil
        end
        if extra_exec then
          local r, e = extra_exec(argv, opts)
          if r ~= nil or e ~= nil then
            return r, e
          end
        end
        return { ok = false, code = 1, stdout = "", stderr = "" }, nil
      end,
      session = {
        list_blocks = function() return { blocks = {} } end,
        new_split = function(args)
          split_calls[#split_calls + 1] = args
          return { block_id = "b_new" }, nil
        end,
      },
      ui = {
        pick = function(spec)
          pick_log[#pick_log + 1] = spec
          p_idx = p_idx + 1
          local ans = pick_answers[p_idx]
          if type(ans) == "table" then
            return ans[1], ans[2]
          end
          return ans, nil
        end,
        input = function(_)
          i_idx = i_idx + 1
          return input_answers[i_idx]
        end,
      },
    }
  end

  local big_items = {}
  for i = 1, 10 do
    big_items[i] = { id = "item_" .. i, title = "entry_" .. i, subtitle = "sub_" .. i }
  end
  setup_ui_mock({ "__filter_all__", "item_10" }, { "entry_10" })
  local chosen = rr.ui.common.pick({ title = "Big List", items = big_items, max_items = 5 })
  assert(chosen == "item_10")
  assert(pick_log[1].title:find("showing 5/10", 1, true))
  assert(pick_log[1].items[1].id == "__filter_all__")
  assert(pick_log[2].items[1].id == "__clear_filter__")
  assert(pick_log[2].items[2].id == "item_10")

  write_file(tmp_base .. "/config/application.rb", "# Rails app\n")
  schema.clear_cache()
  setup_ui_mock({
    "__reload_schema__",
    "orders",
    "fk:users",
    { nil, "cancelled" },
    "copy_md",
    { nil, "cancelled" },
    nil,
  })
  rr.ui.schema.action_schema({ block_id = "b1" }, { editor = "nvim" })
  assert(clipboard_text and clipboard_text:find("## Table `orders`", 1, true))
  assert(pick_log[3].title:find("Schema: orders", 1, true))
  assert(pick_log[4].title:find("Schema: users", 1, true))
  assert(pick_log[5].title:find("Schema: orders", 1, true))

  setup_ui_mock({ "rubocop_changed" }, nil, function(argv, _)
    if argv[1] == "git" and argv[2] == "rev-parse" then
      return { ok = true, stdout = "\n", stderr = "" }, nil
    elseif argv[1] == "git" and argv[4] == "status" then
      return { ok = true, stdout = " M app/models/order.rb\n", stderr = "" }, nil
    end
    return nil, nil
  end)
  rr.ui.run.action_run_anything({ block_id = "b1" }, { editor = "nvim", rubocop_cmd = "bin/rubocop" })
  local found_rubocop_sub = false
  for i = 1, #pick_log[1].items do
    if pick_log[1].items[i].id == "rubocop_changed" then
      found_rubocop_sub = pick_log[1].items[i].subtitle:find("bin/rubocop", 1, true) ~= nil
    end
  end
  assert(found_rubocop_sub == true)
  assert(#split_calls == 1)
  local run_cmd_argv = split_calls[1].layout.options.command
  assert(run_cmd_argv[#run_cmd_argv]:find("bin/rubocop 'app/models/order.rb'", 1, true))

  setup_ui_mock({ "__migrate_status__" }, nil, function(argv, _)
    if argv[1] == "find" then
      return { ok = true, stdout = tmp_base .. "/db/migrate/20260101000000_create_users.rb\n" }, nil
    end
    return nil, nil
  end)
  rr.ui.migrations.action_migrations({ block_id = "b1" }, { editor = "nvim" })
  assert(pick_log[1].title:find("none above schema.rb version", 1, true))
  assert(#split_calls == 1)

  local model = require("rex-rails.model")
  local routes = require("rex-rails.routes")

  write_file(tmp_base .. "/app/models/order.rb", table.concat({
    "class Order < ApplicationRecord",
    "  belongs_to :buyer, class_name: 'User', foreign_key: :user_id",
    "  belongs_to :commentable, polymorphic: true",
    "  has_many :memberships,",
    "    dependent: :destroy",
    "  enum :status, {",
    "    draft: 0,",
    "    paid: 1,",
    "    cancelled: 2",
    "  }",
    "  enum priority: %i[low normal high]",
    "end",
    "",
  }, "\n"))
  local m_info = model.inspect_for_table(tmp_base, "orders")
  assert(m_info.enums.status and m_info.enums.status.summary == "draft(0), paid(1), cancelled(2)")
  assert(m_info.enums.priority and m_info.enums.priority.summary == "low(0), normal(1), high(2)")
  assert(#m_info.associations == 3)
  assert(m_info.associations[1].target_tables[1] == "users")
  assert(m_info.associations[2].polymorphic == true)
  assert(m_info.associations[3].target_tables[1] == "memberships")

  local rb_for_md = assert(schema.parse_schema_rb(tmp_base .. "/db/schema.rb"))
  local rb_map = {}
  for i = 1, #rb_for_md do rb_map[rb_for_md[i].name] = rb_for_md[i] end
  rb_map.orders.columns[#rb_map.orders.columns + 1] = { name = "status", type = "integer", nullable = false }
  local md_with_model = schema.format_markdown(rb_map.orders, m_info)
  assert(md_with_model:find("enum: draft(0), paid(1), cancelled(2)", 1, true))
  assert(md_with_model:find("### Model Associations", 1, true))
  local md_rels_model = schema.format_markdown_with_relations(rb_map.orders, rb_map, m_info)
  assert(md_rels_model:find("## Table `memberships`", 1, true))

  setup_ui_mock({ "orders", "assoc:3", { nil, "cancelled" }, { nil, "cancelled" }, nil })
  rr.ui.schema.action_schema({ block_id = "b1" }, { editor = "nvim" })
  assert(pick_log[2].title:find("Schema: orders", 1, true))
  assert(pick_log[3].title:find("Schema: memberships", 1, true))

  local bm_exec = function(argv, _)
    if argv[1] == "find" then
      return {
        ok = true,
        stdout = tmp_base .. "/db/migrate/20260101000000_create_users.rb\n"
          .. tmp_base .. "/db/migrate/20260102000000_create_orders.rb\n"
          .. tmp_base .. "/db/migrate/20260103000000_add_status_to_orders.rb\n",
      }, nil
    elseif argv[1] == "git" and argv[2] == "rev-parse" and argv[3] == "--verify" then
      return { ok = true, stdout = "", stderr = "" }, nil
    elseif argv[1] == "git" and argv[2] == "rev-parse" and argv[3] == "--show-prefix" then
      return { ok = true, stdout = "\n", stderr = "" }, nil
    elseif argv[1] == "git" and argv[4] == "diff" then
      return { ok = true, stdout = "db/migrate/20260102000000_create_orders.rb\n", stderr = "" }, nil
    elseif argv[1] == "git" and argv[4] == "status" then
      return { ok = true, stdout = "?? db/migrate/20260103000000_add_status_to_orders.rb\n", stderr = "" }, nil
    end
    return nil, nil
  end
  setup_ui_mock({ "__rollback_branch__", "__confirm__" }, nil, bm_exec)
  rr.ui.migrations.action_migrations({ block_id = "b1" }, { editor = "nvim" })
  assert(#split_calls == 1)
  local rb_cmd = split_calls[1].layout.options.command
  assert(rb_cmd[#rb_cmd]:find("db:migrate:down VERSION=20260103000000 && ", 1, true))
  assert(rb_cmd[#rb_cmd]:find("db:migrate:down VERSION=20260102000000", 1, true))

  local sample_out = table.concat({
    "Failed examples:",
    "rspec ./spec/models/old_spec.rb:1 # Old failure",
    "",
    "Failed examples:",
    "\27[31mrspec ./spec/models/order_spec.rb:42\27[0m # Order validates total",
    "rspec ./spec/requests/orders_spec.rb:15 # Orders GET /orders",
  }, "\n")
  local parsed_fail = rspec.parse_failed_output(sample_out)
  assert(#parsed_fail == 2)
  assert(parsed_fail[1].target == "spec/models/order_spec.rb:42" and parsed_fail[1].line == 42 and parsed_fail[1].description == "Order validates total")
  assert(parsed_fail[2].target == "spec/requests/orders_spec.rb:15" and parsed_fail[2].line == 15)

  write_file(tmp_base .. "/spec/examples.txt", table.concat({
    "example_id                           | status | run_time        |",
    "------------------------------------ | ------ | --------------- |",
    "./spec/models/order_spec.rb[1:1]     | passed | 0.01 seconds    |",
    "./spec/models/order_spec.rb[1:2:1]   | failed | 0.12 seconds    |",
  }, "\n") .. "\n")
  local status_fails = rspec.parse_rspec_status(tmp_base)
  assert(#status_fails == 1 and status_fails[1].target == "spec/models/order_spec.rb[1:2:1]" and status_fails[1].file == "spec/models/order_spec.rb")

  setup_ui_mock({ "ex:1", "run" })
  rex.session.list_blocks = function()
    return {
      blocks = {
        { block_id = "b1", window_id = "w1", placement = "placed", label = "shell" },
        { block_id = "b_rspec", window_id = "w1", placement = "placed", label = "rspec: order_spec.rb" },
      },
    }
  end
  rex.block.call = function(_, method, args)
    if method == "process" then
      return { foreground = { cwd = tmp_base } }, nil
    elseif method == "format" and args.block_id == "b_rspec" then
      return { content = "prefix...", id = 7 }, nil
    elseif method == "blob_read" and args.id == 7 then
      if args.offset < 100 then
        return { id = 7, data = "mid", total = 400000, eof = false }, nil
      else
        return { id = 7, data = sample_out, total = 400000, eof = true }, nil
      end
    end
    return nil, nil
  end
  rr.ui.rspec.action_rspec_failed({ block_id = "b1" }, { editor = "nvim" })
  assert(#split_calls == 1)
  local ex_cmd = split_calls[1].layout.options.command
  assert(ex_cmd[#ex_cmd]:find("spec/models/order_spec.rb:42", 1, true))

  write_file(tmp_base .. "/config/routes.rb", "Rails.application.routes.draw do\n  resources :orders\nend\n")
  write_file(tmp_base .. "/app/controllers/orders_controller.rb", table.concat({
    "class OrdersController < ApplicationController",
    "  def index",
    "  end",
    "",
    "  def show",
    "    @order = Order.find(params[:id])",
    "  end",
    "end",
    "",
  }, "\n"))
  local routes_stdout = table.concat({
    "      Prefix Verb   URI Pattern                 Controller#Action",
    "      orders GET    /orders(.:format)           orders#index",
    "             POST   /orders(.:format)           orders#create",
    "       order GET    /orders/:id(.:format)       orders#show",
    "  sidekiq_web        /sidekiq                    Sidekiq::Web",
  }, "\n") .. "\n"
  local parsed_routes = routes.parse_routes_output(routes_stdout)
  assert(#parsed_routes == 4)
  assert(parsed_routes[1].prefix == "orders" and parsed_routes[1].verb == "GET" and parsed_routes[1].controller == "orders" and parsed_routes[1].action == "index")
  assert(parsed_routes[2].prefix == "" and parsed_routes[2].verb == "POST" and parsed_routes[2].action == "create")
  assert(parsed_routes[3].prefix == "order" and parsed_routes[3].action == "show")
  assert(parsed_routes[4].uri == "/sidekiq" and parsed_routes[4].target == "Sidekiq::Web")

  local ctrl_hit = routes.find_controller_action(tmp_base, "orders", "show")
  assert(ctrl_hit and ctrl_hit.rel_path == "app/controllers/orders_controller.rb" and ctrl_hit.line == 5)

  local route_exec_count = 0
  routes.clear_cache()
  setup_ui_mock({ "route:3", "open_ctrl" }, nil, function(argv, _)
    if argv[#argv] and argv[#argv]:find("routes", 1, true) then
      route_exec_count = route_exec_count + 1
      return { ok = true, stdout = routes_stdout, stderr = "" }, nil
    end
    return nil, nil
  end)
  rr.ui.routes.action_routes({ block_id = "b1" }, {
    editor = "nvim",
    projects = {
      [tmp_base] = { rails_cmd = "docker compose exec web bin/rails" },
    },
  })
  assert(route_exec_count == 1)
  assert(#split_calls == 1)
  local open_ctrl_cmd = split_calls[1].layout.options.command
  assert(open_ctrl_cmd[#open_ctrl_cmd]:find("+5", 1, true) and open_ctrl_cmd[#open_ctrl_cmd]:find("orders_controller.rb", 1, true))

  local cached_list, was_cached = routes.load(tmp_base, { rails_cmd = "docker compose exec web bin/rails" })
  assert(#cached_list == 4 and was_cached == true and route_exec_count == 1)

  write_file(tmp_base .. "/config/routes.rb", "Rails.application.routes.draw do\n  resources :orders, only: [:show]\nend\n")
  local reloaded_list, was_cached2 = routes.load(tmp_base, { rails_cmd = "docker compose exec web bin/rails" })
  assert(#reloaded_list == 4 and was_cached2 == false and route_exec_count == 2)

  local resolved = rr.ui.common.resolve_opts({
    rspec_cmd = "bundle exec rspec",
    projects = {
      ["/tmp"] = { rspec_cmd = "short" },
      [tmp_base] = { rspec_cmd = "docker compose exec web bundle exec rspec", rails_cmd = "docker compose exec web bin/rails", bundle_cmd = "docker compose exec web bundle" },
    },
  }, tmp_base)
  assert(resolved.rspec_cmd == "docker compose exec web bundle exec rspec")
  assert(resolved.rails_cmd == "docker compose exec web bin/rails")
  assert(resolved.bundle_cmd == "docker compose exec web bundle")
end
end

local ok, run_err = pcall(run_all_tests)
ok_exec("rm -rf " .. tmp_base)
if not ok then
  error(run_err, 0)
end
print("ALL REX-RAILS LUA 5.1 UNIT TESTS PASSED.")
