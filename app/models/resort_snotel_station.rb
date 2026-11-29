class ResortSnotelStation < ApplicationRecord
  belongs_to :resort
  belongs_to :snotel_station

  validates :snotel_station_id, uniqueness: { scope: :resort_id }
end
