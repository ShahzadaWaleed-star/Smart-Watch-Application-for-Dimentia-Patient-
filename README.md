# MemorAid Patient

MemorAid Patient is a single-screen, voice-first Flutter app for dementia patients. The patient taps one large button, speaks, and the AI replies aloud with calm, short, reassuring responses.

## Features

- Speech input with `speech_to_text`
- Slow spoken responses with `flutter_tts` at speech rate `0.4`
- Gemini API through `http` using the required dementia-friendly system prompt
- Shared Firebase Firestore data by `patientId`
- SOS logging to `incidents/{patientId}/log/{auto-id}`
- Location writes to `locations/{patientId}` every 30 seconds
- Daily reminder reads from `reminders/{patientId}/items`
- Local notifications for reminders
- First-launch `patientId` setup stored in `shared_preferences`

## Setup

1. Add the same Firebase Android config used by the caregiver app:

   `android/app/google-services.json`

2. Put your Gemini API key in `.env`:

   ```env
   GEMINI_API_KEY=your_key_here
   ```

3. Install packages:

   ```bash
   flutter pub get
   ```

4. Run on a physical Android device for microphone, TTS, GPS, and background service testing:

   ```bash
   flutter run
   ```

## Firestore Paths

- Patient profile: `patients/{patientId}` with `name`, `patientName`, or `firstName`
- SOS incidents: `incidents/{patientId}/log/{auto-id}`
- Latest location: `locations/{patientId}`
- Reminders: `reminders/{patientId}/items/{reminderId}`

Reminder items can use:

```json
{
  "message": "Please drink some water.",
  "time": "09:00",
  "acknowledged": false
}
```

## Notes

- The Gemini key is loaded from `.env` with `flutter_dotenv`; it is not hardcoded.
- Background GPS depends on device permissions and Android battery settings.
- Local notifications are scheduled and active app checks speak due reminders, then mark them acknowledged in Firestore.
