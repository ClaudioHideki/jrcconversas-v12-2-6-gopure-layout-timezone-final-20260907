require 'rails_helper'

# The current database must pass normal migration checks before opening a separate R2 database.
config = ActiveRecord::Base.connection_db_config.configuration_hash
abort unless Rails.env.test? && config[:host] == '127.0.0.1' && config[:database] == 'campaign_recovery_gopure_test'

ActiveRecord::Base.establish_connection(config.merge(database: 'gopure_crm_r2_test'))
connection = ActiveRecord::Base.connection
abort unless connection.current_database == 'gopure_crm_r2_test' && connection.tables.empty?

load Rails.root.join('tmp/crm_r2.rb')
abort unless connection.table_exists?(:jrc_crm_commission_programs)
