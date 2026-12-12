require "test_helper"

class WeatherCreateMonitorConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "competing creations produce exactly one monitor" do
    resort = Resort.create!(resort_name: "Concurrent Alta", slug: "alta", latitude: 40.58, longitude: -111.63)
    gate = Queue.new
    threads = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          gate.pop
          WeatherMonitoring::CreateMonitor.call(resort: Resort.find(resort.id))
        end
      end
    end
    2.times { gate << true }
    results = threads.map(&:value)
    assert_equal 1, results.count(&:success?)
    assert_equal "monitor_already_exists", results.find(&:failure?).value[:code]
    ActiveRecord::Base.connection_pool.with_connection(&:clear_query_cache)
    assert_equal 1, ResortWeatherMonitor.where(resort_id: resort.id).count
  ensure
    threads&.each(&:join)
    if resort&.persisted?
      ResortWeatherMonitor.where(resort_id: resort.id).delete_all
      Resort.where(id: resort.id).delete_all
    end
  end
end
