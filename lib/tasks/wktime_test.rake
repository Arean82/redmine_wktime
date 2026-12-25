# The two plugin test suites, so CI runs them as separate jobs and a developer
# runs the same pair locally from the Redmine root:
#
#   RAILS_ENV=test bundle exec rake wktime:test:erpmine
#   RAILS_ENV=test bundle exec rake wktime:test:planner
#
# erpmine covers the ERPmine/HR pages (test/hr except the planner files);
# planner covers the Resource Planner screens and their parity test.
namespace :wktime do
  namespace :test do
    plugin_root = File.expand_path('../..', __dir__)
    redmine_root = File.expand_path('../..', plugin_root)

    planner_files = lambda do
      (Dir[File.join(plugin_root, 'test/hr/planner_*_test.rb')] +
        Dir[File.join(plugin_root, 'test/hr/resource_planner_parity_test.rb')]).sort
    end

    erpmine_files = lambda do
      (Dir[File.join(plugin_root, 'test/hr/*_test.rb')] - planner_files.call).sort
    end

    desc 'Runs the Resource Planner test suite (planner_* and the planner parity test)'
    task :planner do
      files = planner_files.call
      abort('wktime:test:planner: no planner test file found') if files.empty?
      Dir.chdir(redmine_root) { exec('bundle', 'exec', 'rails', 'test', *files) }
    end

    desc 'Runs the ERPmine test suite (test/hr without the planner files)'
    task :erpmine do
      files = erpmine_files.call
      abort('wktime:test:erpmine: no ERPmine test file found') if files.empty?
      Dir.chdir(redmine_root) { exec('bundle', 'exec', 'rails', 'test', *files) }
    end
  end
end
