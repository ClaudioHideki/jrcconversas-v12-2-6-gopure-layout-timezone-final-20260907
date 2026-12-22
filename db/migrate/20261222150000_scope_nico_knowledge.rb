class ScopeNicoKnowledge < ActiveRecord::Migration[7.1]
  def change
    change_table :jrc_nico_knowledge_documents, bulk: true do |t|
      t.string :audience, default: 'internal', null: false
      t.string :source_name
      t.date :expires_on
      t.datetime :disabled_at
      t.datetime :archived_at
      t.bigint :previous_id
      t.text :campaign_answers
      t.index :previous_id, unique: true, name: 'idx_nico_single_successor'
    end
  end
end
