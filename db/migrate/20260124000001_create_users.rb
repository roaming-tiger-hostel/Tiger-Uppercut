# db/migrate/xxx_create_users.rb
class CreateUsers < ActiveRecord::Migration[8.0]
  def change
    create_table :users do |t|
      t.string :email, null: false
      t.string :password_digest  # nullable (passwordless 지원)
      t.string :name, null: false
      t.boolean :is_super_admin, default: false, null: false

      t.timestamps
    end

    add_index :users, :email, unique: true
  end
end
