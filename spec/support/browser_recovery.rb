require "capybara/cuprite"

# When Chrome dies under load: a fresh browser for the next example, start-up backoff, and one retry
# only for the browser's own errors, each one logged. See /docs/developer/testing.
module BrowserRecovery
  START_ATTEMPTS = 3
  LOG_DIR = Rails.root.join("tmp/browser_recovery")

  # Errors that say nothing about the page under test: Chrome died, never started, or couldn't open a tab.
  BROWSER_ERRORS = [ Ferrum::DeadBrowserError, Ferrum::ProcessTimeoutError ].freeze

  class << self
    attr_writer :sleeper, :log_dir

    def events = (@events ||= [])

    def log_dir = (@log_dir || LOG_DIR)

    def sleeper = (@sleeper ||= ->(seconds) { sleep(seconds) })

    def backoff(attempt) = attempt

    def browser_error?(exception)
      case exception
      when RSpec::Core::MultipleExceptionError::InterfaceTag
        exception.all_exceptions.any? && exception.all_exceptions.all? { |inner| browser_error?(inner) }
      when *BROWSER_ERRORS then true
      when Ferrum::TimeoutError then opening_a_tab?(exception)
      else false
      end
    end

    # Runs the example, and once more only if every error came from the browser. An assertion failure,
    # or any other error, is never retried: a test that fails on one run and passes on the next is a bug.
    def run_with_one_retry(example, revive: -> { revive_current_browser })
      example.run
      first = example.exception
      return unless browser_error?(first)

      retry_event = note_event(:retry, example.location, first)
      clear_for_another_run(example)
      revive.call
      example.run
      retry_event[:outcome] = example.exception ? "failed again" : "passed"
      append_to_log(retry_event)
    end

    # Before each system example: a browser left dead by the last example is thrown away, so the driver
    # starts a fresh one when this example first needs it.
    def revive_current_browser
      driver = Capybara.current_session.driver
      return unless driver.is_a?(Capybara::Cuprite::Driver)

      browser = driver.instance_variable_get(:@browser)
      return if browser.nil? || alive?(browser)

      note_event(:restart, RSpec.current_example&.location, Ferrum::DeadBrowserError.new)
      discard(driver)
    end

    def discard(driver)
      browser = driver.instance_variable_get(:@browser)
      begin
        browser&.quit
      rescue StandardError
        browser&.process&.stop
      end
      driver.instance_variable_set(:@browser, nil)
    end

    def alive?(browser)
      return false unless browser.client

      browser.client.command("Browser.getVersion")
      true
    rescue Ferrum::Error
      false
    end

    def note_event(kind, location, error, **details)
      error = error.all_exceptions.first if error.is_a?(RSpec::Core::MultipleExceptionError::InterfaceTag)
      event = { kind: kind.to_s, spec: location.to_s, error: "#{error.class}: #{error.message.lines.first&.strip}",
                worker: ENV.fetch("TEST_ENV_NUMBER", "").then { |n| n.empty? ? "1" : n } }.merge(details)
      # spec/system/browser_recovery_spec.rb kills its own Chrome; say so, so nobody chases it.
      event[:note] = "deliberate" if RSpec.current_example&.metadata&.dig(:kills_its_browser)
      events << event
      append_to_log(event) unless kind == :retry
      event
    end

    def summary
      return if events.empty?

      lines = events.map do |event|
        [ event[:kind], event[:spec], event[:error], event[:outcome], event[:note] ].compact.join(" | ")
      end
      "Browser recovery (#{events.size}):\n  #{lines.join("\n  ")}"
    end

    private

    def opening_a_tab?(exception)
      exception.command == "Target.createTarget" ||
        Array(exception.backtrace).any? { |frame| frame.include?("Ferrum::Context#create_target") }
    end

    def clear_for_another_run(example)
      example.example.instance_variable_set(:@exception, nil)
      example.example_group_instance.instance_variable_set(:@__memoized, nil)
    end

    def append_to_log(event)
      FileUtils.mkdir_p(log_dir)
      File.open(Pathname(log_dir).join("worker-#{event[:worker]}.log"), "a") { |file| file.puts(event.to_json) }
    end
  end

  # Chrome starting under load can miss its launch budget once and make it the next time.
  module StartWithBackoff
    private

    def start
      attempt = 0
      begin
        attempt += 1
        super
      rescue Ferrum::ProcessTimeoutError, Ferrum::DeadBrowserError => error
        raise if attempt >= START_ATTEMPTS

        BrowserRecovery.note_event(:start_retry, RSpec.current_example&.location, error, attempt: attempt)
        BrowserRecovery.sleeper.call(BrowserRecovery.backoff(attempt))
        retry
      end
    end
  end

  # Resetting a browser that has already died has nothing to reset; failing the finished example for it
  # only hides where the death happened. The next example gets a fresh browser.
  module ResetForgivesADeadBrowser
    def reset!
      super
    rescue Ferrum::DeadBrowserError => error
      BrowserRecovery.note_event(:restart, RSpec.current_example&.location, error)
      BrowserRecovery.discard(self)
    end
  end
end

Capybara::Cuprite::Browser.prepend(BrowserRecovery::StartWithBackoff)
Capybara::Cuprite::Driver.prepend(BrowserRecovery::ResetForgivesADeadBrowser)

RSpec.configure do |config|
  config.around(:each, type: :system) { |example| BrowserRecovery.run_with_one_retry(example) }

  config.after(:suite) do
    summary = BrowserRecovery.summary
    RSpec.configuration.reporter.message("\n#{summary}") if summary
  end
end
