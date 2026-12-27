# Backup and sign-in: rules and test scenarios

## Rules

1. The app works fully without an account. Data is always saved on the phone first.
2. Nothing is uploaded until the user signs in. Signing in is what turns backup on.
3. Sign-up and sign-in are the same button. A first sign-in creates the account.
4. Backup is one-way, phone to cloud. The cloud never changes the phone's data
   unless the user picks a restore option.
5. A backup or restore either completes fully or changes nothing.
6. The server keeps the last 7 daily backups, so one bad backup can't destroy
   the good ones.
7. A backup failure never blocks or slows the app.

## When backup runs

- Daily, after 9 pm local time, if something changed since the last backup.
- Only with a network connection. On failure: retry with growing delays.
- Android may delay background work (Xiaomi, battery saver, force-stop), so the
  app also catches up when opened or resumed, if a backup is due.
- "Back up now" in Settings at any time.
- Home shows a warning after 3 days without a successful backup while changes wait.

## Scenarios

Auto = automated test, Phone = checked by hand on a device.

### A. The invitation popup

| # | Scenario | Expected | How |
|---|---|---|---|
| A1 | Brand-new user, no transactions | No popup | Auto |
| A2 | Signed out, 5 or more transactions | Popup appears once on opening Home | Auto |
| A3 | "Not now" | Closes; asks again after 7 days | Auto |
| A4 | "Don't show again" | Never again; Settings still offers sign-in | Auto |
| A5 | Back button or tap outside | Same as "Not now" | Auto |
| A6 | Signed in | Never shown | Auto |
| A7 | Phone clock moved backwards | No repeated popups, no crash | Auto |

### B. Sign-in

| # | Scenario | Expected | How |
|---|---|---|---|
| B1 | New user signs in | Account created, first backup made at once | Phone |
| B2 | User cancels the Google sheet | Back to where they were, no error | Auto |
| B3 | Offline | "Check your connection", still signed out | Auto |
| B4 | Server down | Friendly message, still signed out, data untouched | Auto |
| B5 | No Google account on the phone | Clear message | Phone |
| B6 | Double tap on the button | One sign-in only | Auto |
| B7 | Forged, expired or wrong-app Google token | Server refuses (401) | Auto |
| B8 | App killed during sign-in | Opens signed out, or signed in; never half | Phone |

### C. Existing backup found at sign-in

| # | Scenario | Expected | How |
|---|---|---|---|
| C1 | New phone, no transactions, backup exists | Offer restore; nothing is uploaded first | Auto |
| C2 | Phone has data and backup exists | Ask: combine, use backup, or keep phone's | Auto |
| C3 | Combine, same transaction on both | Appears once, phone's version wins | Auto |
| C4 | Combine, category with same name and type | Reused, not duplicated | Auto |
| C5 | Combine, different category IDs on the two phones | Transactions keep the right category | Auto |
| C6 | User closes the question | No backup overwrites anything until answered; asked again | Auto |
| C7 | Backup made by a newer app version | "Update ExpenseMate", nothing changes | Auto |
| C8 | Damaged backup | Error, phone's data unchanged | Auto |
| C9 | Restore interrupted half-way | Rolled back, old data intact | Auto |
| C10 | Backup in a different currency | Use backup: its currency. Combine: refused with a reason | Auto |

### D. Making backups

| # | Scenario | Expected | How |
|---|---|---|---|
| D1 | Evening, changes exist, online | Backed up | Auto |
| D2 | No changes | Nothing sent | Auto |
| D3 | Offline at 9 pm | Retried later, and on next open | Auto |
| D4 | Phone off at 9 pm | Backed up at next chance | Auto |
| D5 | Transaction added while uploading | Still counted as waiting for the next backup | Auto |
| D6 | App in use while the background job runs | One backup, no lost data | Auto |
| D7 | Second phone backed up in between | Not overwritten; user is asked (as C2) | Auto |
| D8 | Response lost after the server saved it | Retry is harmless | Auto |
| D9 | User deleted everything, then backup runs | Uploaded; earlier daily backups remain | Auto |
| D10 | Very large data | Compressed; refused with a clear message above the limit | Auto |
| D11 | Clock or time zone changes | At most an extra or late backup, never none | Auto |

### E. Session, sign-out, deletion

| # | Scenario | Expected | How |
|---|---|---|---|
| E1 | Sign out | Data stays on the phone, backup stops, cloud copy kept | Auto |
| E2 | Sign out with changes waiting | Warned first, offered "Back up and sign out" | Auto |
| E3 | Sign out while offline | Works | Auto |
| E4 | Session expired or revoked | "Sign in again"; phone's data untouched | Auto |
| E5 | Different account signs in on the same phone | Treated as C1/C2 for that account | Auto |
| E6 | Delete account | Confirmed first; all cloud data removed, phone's data stays | Auto |
| E7 | Delete account while offline | Fails clearly, account still there | Auto |
| E8 | Delete from the web, without the app | Works (required by Google Play) | Phone |

### F. Security and privacy

| # | Scenario | Expected | How |
|---|---|---|---|
| F1 | User A asks for user B's data | Impossible: identity comes only from the session | Auto |
| F2 | Session tokens | Stored hashed on the server, kept out of Android's own backup | Auto |
| F3 | Traffic | HTTPS only | Auto |
| F4 | Someone floods the server | Size limit and rate limit | Auto |
| F5 | Logs | No amounts, titles, emails or tokens | Review |
| F6 | Privacy wording | App, policy and Play "Data safety" all match | Review |
