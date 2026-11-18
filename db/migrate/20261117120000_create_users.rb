class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :oid, null: false
      t.string :tid, null: false
      t.string :role, null: false
      t.string :name
      t.string :email

      t.timestamps
    end

    add_index :users, [ :oid, :tid ], unique: true
  end
end
