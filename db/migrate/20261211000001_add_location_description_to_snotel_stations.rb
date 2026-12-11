class AddLocationDescriptionToSnotelStations < ActiveRecord::Migration[8.0]
  def change
    add_column :snotel_stations, :location_description, :string
  end
end
