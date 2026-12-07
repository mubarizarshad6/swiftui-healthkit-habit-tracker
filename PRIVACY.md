# Tend privacy

Tend is a sample app. This describes what the app in this repository does with data.

- **Apple Health.** Tend reads daily totals (steps, exercise minutes, active energy, mindful minutes, sleep) only for the habits you link to Apple Health. It never writes to Apple Health. Health data is not sent to any server, including when sync is on: only whether a habit was done and the day's total are stored with the habit.
- **On this iPhone.** Habits and check-ins are stored on the device with SwiftData, in an App Group shared with the Tend widget.
- **Sync (optional).** If you sign in with Apple, habits and check-ins are copied to the app's Supabase project so they sync across your devices. Row Level Security limits every row to your account. You can delete the account and everything stored with it from Settings.
- **Purchases.** Subscriptions are handled by the App Store. Tend checks your entitlement with StoreKit on the device and does not see payment details.
- **No tracking.** No analytics, advertising or third-party SDKs other than Supabase.
