# frozen_string_literal: true

# The one multiplayer table this process serves. It is built on first use,
# so rake tasks and consoles never load the snapshot or start its threads.
# Puma starts it as it boots (config/puma.rb).
class SharedGameEngine
  def initialize
    @lock = Mutex.new
  end

  def engine
    @engine || @lock.synchronize { @engine ||= boot }
  end

  def respond_to_missing?(name, include_private = false)
    GameEngine.method_defined?(name) || super
  end

  def method_missing(name, ...)
    engine.public_send(name, ...)
  end

  private

  def boot
    snapshot_store = GameStateStore
    payload = nil
    begin
      payload, _version = snapshot_store.load
    rescue StandardError => e
      Rails.logger.error "[GameEngine] Snapshot load failed (#{e.class}: #{e.message}); persistence disabled until restart"
      snapshot_store = nil
    end

    engine = build(snapshot_store)
    if payload
      begin
        engine.restore_from!(payload)
        Rails.logger.info "[GameEngine] Restored multiplayer state from database"
      rescue StandardError => e
        Rails.logger.error "[GameEngine] Snapshot restore failed (#{e.class}: #{e.message}); starting a fresh round"
        engine.start_new_round
      end
    else
      engine.start_new_round
      Rails.logger.info "[GameEngine] Started #{snapshot_store ? 'fresh' : 'temporary, unsaved'} multiplayer round"
    end
    engine
  end

  def build(snapshot_store)
    engine = GameEngine.new(auto_start: false, snapshot_store: snapshot_store, logger: Rails.logger)
    engine.broadcaster = ->(state) { ActionCable.server.broadcast("game", state) }
    engine
  end
end
