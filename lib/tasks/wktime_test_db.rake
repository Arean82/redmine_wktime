namespace :wktime do
  namespace :test_db do
    desc 'Rebuilds the test database with the standard rake tasks and records the plugin migration versions'
    task :prepare => :environment do
      Rake::Task['db:drop'].invoke
      Rake::Task['db:create'].invoke
      Rake::Task['db:migrate'].invoke
      Rake::Task['wktime:test_db:mark_migrated'].invoke
      Rake::Task['wktime:test_db:builtin_groups'].invoke
      Rake::Task['wktime:test_db:fts_partitions'].invoke
    end

    desc "Creates this year's and next year's fts_targets partition when full_text_search is installed"
    task :fts_partitions => :environment do
      unless defined?(FullTextSearch::Partition) && FullTextSearch::Partition.partitioned?
        next
      end
      [Date.current.year, Date.current.year + 1].each do |year|
        FullTextSearch::Partition.ensure_created(year)
      end
      puts 'redmine_wktime: fts_targets partitions present'
    end

    desc 'Creates the two Redmine builtin groups that the schema file does not carry'
    task :builtin_groups => :environment do
      unless GroupAnonymous.any?
        group = GroupAnonymous.new(:lastname => 'Anonymous users')
        group.status = 1
        group.save(:validate => false)
      end
      unless GroupNonMember.any?
        group = GroupNonMember.new(:lastname => 'Non member users')
        group.status = 1
        group.save(:validate => false)
      end
      puts 'redmine_wktime: builtin groups present'
    end

    desc 'Records the redmine_wktime migrations as applied in the current database'
    task :mark_migrated => :environment do
      plugin = Redmine::Plugin.find(:redmine_wktime)
      schema_migration = ActiveRecord::Base.connection_pool.schema_migration
      existing = schema_migration.versions.map(&:to_s)
      recorded = 0
      plugin.migrations.each do |version|
        key = "#{version}-#{plugin.id}"
        next if existing.include?(key)
        schema_migration.create_version(key)
        recorded += 1
      end
      puts "redmine_wktime: #{recorded} plugin migration version(s) recorded"
    end
  end
end
