require "test_helper"
require "rake"

class SnotelTaskTest < ActiveSupport::TestCase
  setup do
    load Rails.root.join("lib/tasks/snotel.rake") unless Rake::Task.task_defined?("snotel:run_due")
    Rake::Task.define_task(:environment)
    Rake::Task["snotel:run_due"].reenable
  end

  test "task invokes the independent runner and emits its summary" do
    Snotel::ScheduledRunner.expects(:call).returns(ServiceResult.new(success: true, value: { candidate_count: 0, outcomes: [] }))
    WeatherMonitoring::ScheduledRun.expects(:call).never
    output, = capture_io { Rake::Task["snotel:run_due"].invoke }
    message = JSON.parse(output)
    assert_equal "snotel.completed", message["event"]
    assert_equal true, message["success"]
    assert_equal 0, message["candidate_count"]
  end

  test "task exits nonzero when a station fails" do
    Snotel::ScheduledRunner.expects(:call).returns(ServiceResult.new(success: false, value: { failed_count: 1, outcomes: [] }))
    error = assert_raises(SystemExit) { capture_io { Rake::Task["snotel:run_due"].invoke } }
    refute error.success?
  end
end
