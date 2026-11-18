class CreateApiClients < ActiveRecord::Migration[8.1]
  def change
    create_table :api_clients do |t|
      t.string :client_id, null: false
      t.string :secret_digest, null: false
      t.string :role, null: false
      t.boolean :active, null: false, default: true
      t.datetime :secret_expires_at, null: false

      t.timestamps
    end

    add_index :api_clients, :client_id, unique: true
  end
end
