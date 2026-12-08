# frozen_string_literal: true

module Admin
  # Private admin-only view for results email capture & retention metrics.
  class EmailMetricsController < BaseController
    def show
      @metrics = EmailMetrics.compute
      @generated_at = Time.current.in_time_zone(EmailMetrics::ZONE)

      respond_to do |format|
        format.html
        format.json { render json: @metrics.merge(generated_at: @generated_at.iso8601) }
      end
    end
  end
end
