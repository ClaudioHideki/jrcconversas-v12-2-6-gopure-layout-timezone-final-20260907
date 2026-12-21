class CreateJrcCampaignSequences < ActiveRecord::Migration[7.1]
  def change
    create_sequences
    create_responses
  end

  private

  def create_sequences
    create_table :jrc_campaign_sequences do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :inbox_id, null: false
      t.bigint :list_id, null: false
      t.string :name, null: false
      t.jsonb :settings, null: false, default: {}
      t.jsonb :offers, null: false, default: []
      t.timestamps
      t.index [:account_id, :name], unique: true
    end
  end

  def create_responses
    create_table :jrc_campaign_responses do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :sequence_id, null: false
      t.integer :offer_index, null: false
      t.bigint :campaign_id
      t.bigint :message_id, null: false
      t.string :phone, null: false
      t.string :kind, null: false
      t.timestamps
      t.index [:account_id, :phone], unique: true, where: "kind = 'stop'", name: :jrc_unique_promo_stop
      t.index [:sequence_id, :offer_index, :phone, :kind], unique: true, name: :jrc_unique_offer_response
      t.index [:account_id, :message_id], unique: true
    end
  end
end
