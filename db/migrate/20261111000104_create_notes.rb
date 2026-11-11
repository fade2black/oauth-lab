class CreateNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :notes do |t|
      t.string :owner_tid
      t.string :owner_oid
      t.text :body

      t.timestamps
    end
  end
end
