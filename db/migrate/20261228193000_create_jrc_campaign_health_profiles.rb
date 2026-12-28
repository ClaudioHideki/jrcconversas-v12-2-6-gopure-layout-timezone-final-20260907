class CreateJrcCampaignHealthProfiles < ActiveRecord::Migration[7.1]
  def change
    create_table :jrc_campaign_health_profiles do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.jsonb :settings, null: false, default: {}
      t.jsonb :samples, null: false, default: {}
      t.timestamps
    end
  end
end
