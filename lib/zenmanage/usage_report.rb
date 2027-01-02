# frozen_string_literal: true

module Zenmanage
  # The usage report of a flag from {FlagManager#all}, sent once: when the flag's value is first
  # read. Copies of the flag share it.
  #
  # @api private
  class UsageReport
    def initialize(&send_report)
      # A queue rather than a Mutex, which can't be locked in a signal handler.
      @pending = Queue.new << send_report
    end

    # @return [void]
    def send_once
      @pending.pop(true).call unless @pending.empty?
    rescue ThreadError
      # Another thread took it between the two calls.
      nil
    end

    # A flag an app stores, for example in a Rails cache, has nothing to send when it's read back.
    def marshal_dump
      nil
    end

    def marshal_load(_)
      @pending = Queue.new
    end
  end
end
