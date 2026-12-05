-- Standalone Lua 5.1 unit tests for rex-rails (no Rex binary required; runs in CI).
package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path

local gems = require("rex-rails.gems")
local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")
local schema = require("rex-rails.schema")

-- Helper to create a temporary fixture directory
local tmp_base = os.tmpname()
os.remove(tmp_base)
assert(os.execute("mkdir -p " .. tmp_base .. "/config " .. tmp_base .. "/db " .. tmp_base .. "/app/models") == 0
  or os.execute("mkdir -p " .. tmp_base .. "/config " .. tmp_base .. "/db " .. tmp_base .. "/app/models") == true)

local function write_file(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

write_file(tmp_base .. "/Gemfile", 'source "https://rubygems.org"\ngem "rails"\n')
write_file(tmp_base .. "/config/application.rb", "# Rails app\n")
write_file(tmp_base .. "/app/models/user.rb", "class User < ApplicationRecord; end\n")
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
  'ActiveRecord::Schema[7.1].define(version: 2026_01_01) do',
  '  create_table "users", comment: "Users table", force: :cascade do |t|',
  '    t.string "email", null: false, comment: "Email address"',
  '    t.integer "role", default: 0, null: false',
  '    t.index ["email"], name: "idx_users_email", unique: true',
  '  end',
  '  add_foreign_key "orders", "users", column: "user_id"',
  'end',
  '',
}, "\n"))

write_file(tmp_base .. "/db/structure.sql", table.concat({
  "CREATE TABLE `orders` (",
  "  `id` bigint NOT NULL AUTO_INCREMENT,",
  "  `user_id` bigint NOT NULL COMMENT 'Owner user ID',",
  "  `total` int NOT NULL DEFAULT '0',",
  "  PRIMARY KEY (`id`),",
  "  UNIQUE KEY `idx_orders_user_id` (`user_id`),",
  "  CONSTRAINT `fk_orders_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`)",
  ") ENGINE=InnoDB COMMENT='Orders table';",
  "",
  'CREATE TABLE public.invoices (',
  '  id bigint NOT NULL,',
  '  amount numeric(10,2) NOT NULL DEFAULT 0,',
  '  created_at timestamp without time zone NOT NULL',
  ');',
  'CREATE UNIQUE INDEX idx_invoices_id ON public.invoices USING btree (id);',
  "",
}, "\n"))

-- 1. Project root detection + singular model lookup
assert(project.find_rails_root(tmp_base .. "/app/models") == tmp_base)
local models = project.model_candidates(tmp_base, "users")
assert(#models == 1 and models[1] == tmp_base .. "/app/models/user.rb")

-- 2. schema.rb parser
local rb_tables, rb_err = schema.parse_schema_rb(tmp_base .. "/db/schema.rb")
assert(rb_tables and #rb_tables == 1, tostring(rb_err))
assert(rb_tables[1].name == "users" and rb_tables[1].comment == "Users table")
assert(#rb_tables[1].columns == 2 and rb_tables[1].columns[1].nullable == false)
assert(#rb_tables[1].indexes == 1 and rb_tables[1].indexes[1].unique == true)

-- 3. structure.sql parser (both MySQL & PostgreSQL)
local sql_tables, sql_err = schema.parse_structure_sql(tmp_base .. "/db/structure.sql")
assert(sql_tables and #sql_tables == 2, tostring(sql_err))
-- Sorted alphabetically: invoices, orders
assert(sql_tables[1].name == "invoices" and #sql_tables[1].columns == 3 and #sql_tables[1].indexes == 1)
assert(sql_tables[2].name == "orders" and sql_tables[2].comment == "Orders table")
assert(#sql_tables[2].columns == 3 and sql_tables[2].columns[2].comment == "Owner user ID")
assert(#sql_tables[2].foreign_keys == 1 and sql_tables[2].foreign_keys[1].to_table == "users")

local md = schema.format_markdown(sql_tables[2])
assert(md:find("`user_id`", 1, true) and md:find("Owner user ID", 1, true))

-- 4. Gemfile.lock parser
local glist, gerr = gems.parse_gemfile_lock(tmp_base)
assert(glist and #glist == 3, tostring(gerr))
assert(glist[1].name == "activesupport" and glist[2].name == "rails" and glist[3].name == "rspec-rails")

-- 5. RSpec candidate mapping
local c1 = rspec.spec_candidates_for_file("app/models/order.rb")
assert(c1[1] == "spec/models/order_spec.rb")
local c2 = rspec.spec_candidates_for_file("app/controllers/api/orders_controller.rb")
assert(c2[1] == "spec/controllers/api/orders_controller_spec.rb")
assert(c2[2] == "spec/requests/api/orders_spec.rb")
local c3 = rspec.spec_candidates_for_file("lib/billing/calculator.rb")
assert(c3[1] == "spec/lib/billing/calculator_spec.rb")

-- 6. setup() registers all 5 actions and keybindings with stubbed rex global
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
assert(actions.rails_schema and actions.rails_rspec_related and actions.rails_rspec_failed
  and actions.rails_gem_source and actions.rails_run)
assert(bindings["ctrl+b>r>s"] == "rails_schema")

os.execute("rm -rf " .. tmp_base)
print("ALL REX-RAILS LUA 5.1 UNIT TESTS PASSED.")
