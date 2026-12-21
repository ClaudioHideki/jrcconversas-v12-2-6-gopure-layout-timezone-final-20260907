module JrcCampaigns::CampaignParameters
  private

  def audience_preview_params
    params.require(:campaign).permit(:audience_type, :delivery_channel, :inbox_id,
                                     campaign_inboxes_attributes: [:inbox_id, :enabled, :position], audience_config: {})
  end

  def test_message_params
    params.require(:test_message).permit(
      :delivery_channel,
      :phone_number,
      :email,
      :inbox_id,
      :idempotency_key,
      :operator_confirmed,
      step: [
        :kind, :subject, :body, :media_url, :file_name, :media_asset_id, :template_name, :template_namespace, :template_language,
        { template_params: {}, inbox_overrides: {}, excel_variables: {} }
      ]
    )
  end

  def campaign_params
    params.require(:campaign).permit(
      :name, :delivery_channel, :trigger_type, :scheduled_at, :audience_type, :message_body, :inbox_id, :rotation_mode, :delay_min_seconds,
      :delay_max_seconds,
      :conversation_mode,
      audience_config: {}, sending_window: {}, recurrence_config: {}, follow_up_config: {},
      campaign_inboxes_attributes: [:id, :inbox_id, :position, :weight, :enabled, :_destroy],
      steps_attributes: [:id, :position, :kind, :subject, :body, :media_url, :file_name, :media_asset_id, :template_name, :template_namespace,
                         :template_language,
                         :delay_after_seconds, :only_if_no_reply, :follow_up_after_hours, :_destroy, { template_params: {}, inbox_overrides: {} }]
    )
  end

  def duplicate_attributes
    @campaign.attributes.slice(
      'delivery_channel', 'audience_type', 'audience_config', 'message_body', 'inbox_id', 'rotation_mode', 'delay_min_seconds',
      'delay_max_seconds', 'sending_window', 'conversation_mode', 'recurrence_config', 'follow_up_config'
    ).merge(
      'name' => "#{@campaign.name} (cópia)",
      'status' => 'draft',
      'trigger_type' => 'manual',
      'scheduled_at' => nil,
      'started_at' => nil,
      'paused_at' => nil,
      'completed_at' => nil,
      'last_execution_at' => nil,
      'created_by_id' => Current.user.id,
      'sent_count' => 0, 'failed_count' => 0, 'delivered_count' => 0,
      'read_count' => 0, 'replied_count' => 0, 'clicked_count' => 0
    )
  end
end
