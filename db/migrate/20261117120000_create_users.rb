class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :sub, null: false
      t.string :iss, null: false
      t.string :role, null: false
      t.string :name
      t.string :email

      t.timestamps
    end

    add_index :users, [ :sub, :iss ], unique: true
  end
end
