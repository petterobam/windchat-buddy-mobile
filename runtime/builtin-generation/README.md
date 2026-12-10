# Built-in image and video generation

These are the model-facing image/video tools from `dsh-plugin-desktop`, packaged
as one profile bundle for the mobile embedded runtime. Each tool module also
owns the settings schema used by the mobile switches and default-model picker.

- Source package: `dsh-plugin-desktop` in the sibling `windchat-buddy` checkout.
- The compiled dependency chunks are committed so the mobile runtime does not
  install a marketplace plugin to obtain image/video generation.
- Mobile-specific changes:
  - MaaS and queue URLs go through
    `https://chat.huacemedia.com/api/mobile/model-proxy`.
  - Chat media uploads read the rotating WindChat token from the local DSH
    credential `WIND_CHAT_ACCESS_TOKEN`.
  - Desktop wording and user-agent strings become mobile wording.
- Both feature switches default to off. Enabling registers the corresponding
  model tools in the embedded DSH host; disabling removes them.
- The bundle is shipped in the runtime and is auto-selected into existing
  profiles by the app. It is not a marketplace install.
