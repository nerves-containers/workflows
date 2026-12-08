import Config

Application.start(:nerves_bootstrap)

config :nerves, :firmware, rootfs_overlay: "rootfs_overlay"
config :shoehorn, init: [:nerves_runtime]
config :logger, level: :info
