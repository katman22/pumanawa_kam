namespace :snotel do
  desc "Synchronously acquire observations for enabled SNOTEL stations that are due."
  task run_due: :environment do
    result = Snotel::ScheduledRunner.call
    puts JSON.generate(event: "snotel.completed", success: result.success?, **result.value)
    abort "Scheduled SNOTEL acquisition failed." if result.failure?
  end
end
