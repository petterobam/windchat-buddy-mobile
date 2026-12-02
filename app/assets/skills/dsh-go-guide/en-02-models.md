# Huace models

有风 Buddy Mobile uses the Huace models available to the signed-in 有风 account. After sign-in the app synchronizes the model list, stores only the model choice, and never stores a personal MaaS API key. Model calls use a short-lived credential and a controlled proxy from 有风 Chat.

## Sync and selection

Open **Connect to my 有风 Buddy**. The **Huace models** row on the account card shows the current model, a sync state, or a retry action if synchronization fails. Tap the row to choose from the synchronized models; the choice stays on this phone.

Model synchronization never blocks QR pairing, paired computers, messages, or offline cache export. If the network is unavailable or the login expires, the model row reports the failure and synchronizes again after the next sign-in.

## In a new chat

The model capsule shows the model used by the current chat. New chats keep the most recent choice; changing a chat model does not alter choices on another computer or phone.

## Security and privacy

The phone holds only a short-lived model proxy credential, never a personal MaaS API key. When the login expires, the local model credential is cleared and synchronized again after sign-in.

<!-- nav: commonSettings,windChatModelsTitle -->
`Settings › Huace models` · [Open](dshgo://open/models)
