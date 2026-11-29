# App Store submission — מספר רכב (₪10)

Bundle ID: `il.misparrechev.app` · Version 1.1 (3) · iPhone only · Hebrew

## Steps

1. **Paid Apps Agreement (one-time, do first)** — [App Store Connect](https://appstoreconnect.apple.com) → Business (Agreements, Tax, and Banking) → sign **Paid Applications**, add bank account + tax forms (W-8BEN for non-US). Paid apps can't go live without it; approval can take a day or two.
2. **Create the app** — My Apps → **+** → New App: iOS · Name + Primary Language (Hebrew) from below · Bundle ID `il.misparrechev.app` (if it's not in the dropdown, archive once in Xcode first — automatic signing registers it) · SKU: `misparrechev`.
3. **Price** — Pricing and Availability → Add Price → base country **Israel** → pick the point closest to ₪10 (Apple only offers fixed points, e.g. **₪9.90**).
4. **App Privacy tab** — paste the Privacy Policy URL, then "Get Started" → **Data Not Collected** (answer No to collection — nothing leaves the device).
5. **Version page (1.0)** — paste Description / Keywords / Subtitle / URLs from below. Category: **Utilities**. Age Rating questionnaire: answer None to everything → 4+.
6. **Screenshots** — see bottom. Take them, send them to me, I'll clean them, then upload under "6.9-inch Display".
7. **Upload the build** — `xcodegen generate` → open Xcode → target device "Any iOS Device (arm64)" → Product ▸ Archive → Distribute App ▸ App Store Connect ▸ Upload. When it appears (~15 min), select it in the version page's Build section. (Export-compliance question won't appear — already answered in project.yml.)
8. **App Review Information** — paste the review notes below, fill your name/phone/email, leave **Sign-in required** unchecked.
9. **Add for Review → Submit**.

---

## Copy-paste fields

### Name (App Information)
```
מספר רכב
```
The name is exactly these two words and nothing else. App Store names must be unique: if App Store Connect says the name is taken, use `מספר רכב – בדיקת רכב לפי מספר` as the fallback.

### Subtitle
```
סריקת לוחית רישוי, טסט ומחירון
```

### Promotional Text (editable anytime, no review needed)
```
כל האמת על כל רכב בישראל — טסט, ריקולים, בעלויות, מחירון וטווח חשמלי. הקלידו מספר או סרקו לוחית במצלמה וקבלו תשובה בשניות. בלי פרסומות, בלי חשבון.
```

### Description
```
הקלידו מספר רכב — או פשוט סרקו את הלוחית עם המצלמה — וקבלו מיד את כל המידע הרשמי על כל רכב בישראל:

• יצרן, דגם, שנת ייצור, צבע ורמת גימור
• תוקף טסט ורישיון רכב
• ריקולים פתוחים מהיצרן
• היסטוריית בעלויות וקילומטראז'
• מפרט טכני: כוח סוס, גיר, הנעה, כריות אוויר ומערכות בטיחות מתקדמות
• מדד זיהום אוויר וניקוד אבזור בטיחותי
• מחיר מחירון של רכב חדש והערכת שווי משומש
• טווח נסיעה חשמלי (WLTP) לרכבים חשמליים והיברידיים נטענים
• זיהוי רכב מבוטל (ירד סופית מהכביש)

הרכב שלי: הצמידו את הרכב שלכם והוסיפו ווידג'ט למסך הבית — כך תראו בכל רגע כמה ימים נותרו עד הטסט, ישירות מהווידג'ט ובלי לפתוח את האפליקציה. תקבלו גם תזכורות לקראת מועד הטסט והתראה אם נפתח ריקול חדש.

חוסכים זמן בקניית רכב יד שנייה: מיד אחרי חיפוש — בהקלדה או בסריקה במצלמה — מספר הרכב מועתק אוטומטית ללוח. עוברים לאפליקציית מחירון לוי יצחק, מדביקים, ומקבלים הערכת מחיר — בלי להקליד את המספר פעמיים.

חיפושים אחרונים נשמרים במכשיר וזמינים גם ללא אינטרנט. ייצוא דוח PDF בלחיצה אחת.

כל הנתונים מגיעים ישירות ממאגרי המידע הפתוחים הרשמיים של ממשלת ישראל (data.gov.il). האפליקציה אינה אוספת מידע אישי — ללא חשבון, ללא פרסומות, ללא מעקב.
```

### Keywords (Hebrew localization)
```
ריקול,בעלות,קילומטראז,יד,שניה,משרד,התחבורה,רישיון,חשמלי,מס,פרטי,בדיקה,איתור,היסטוריה,מכונית,אוטו
```

### Keywords (English (U.K.) localization, see "Being found" below)
```
mispar,rechev,car,plate,israel,vehicle,check,license,number,recall,test,vin,history,price,owner
```

### Being found for "מספר רכב"

App Store search ranks on the **name, subtitle and keyword field** entered in App Store Connect (not on anything inside the binary), then on downloads and ratings. What is set up for it:

- **The name is exactly `מספר רכב`.** An exact, whole-name match is the strongest signal there is. If the fallback name is ever needed, keep the phrase first and unbroken.
- **Primary language is Hebrew**, and the build ships a `he.lproj`, so the store lists the app as Hebrew.
- **No word is repeated** across name, subtitle and keywords. Apple indexes each word once and combines them itself, so `רכב` in the name already covers "בדיקת רכב", "מחירון רכב", "רכב חשמלי" and so on. Keywords are single words, comma separated, no spaces.
- **Add an English (U.K.) localization** (version page, language menu, Add). The Israeli storefront indexes both Hebrew and English (U.K.) metadata, which doubles the keyword space. Use the same Hebrew name and subtitle there, and the English keyword line above.
- Availability: Israel only is enough. Ratings matter after launch, so the search rank for a new app with no ratings starts low and climbs with installs; nothing in the metadata can guarantee the first position on day one.

### Support URL / Privacy Policy URL (same page for both)
```
https://m4r53l.github.io/MisparRechev-privacy
```
The page is `docs/index.html` (Hebrew + English, includes contact email). To publish: commit + push it, then GitHub → repo → Settings → Pages → Source: "Deploy from a branch" → Branch: `main`, folder: `/docs` → Save. Live in ~1 minute. Marketing URL — optional, leave empty.

### App Review Information → Notes
Where: version page → scroll to **App Review Information** → "Notes" box.
```
This app looks up Israeli vehicles by their license-plate number using Israel's official open-government-data portal (data.gov.il). All displayed data is public government data. The API is free and key-less — no login, no account, no server of our own.

The app is in Hebrew (RTL) and targets the Israeli market only.

To test, type any of these real plate numbers in the search field:
- 5970065 — private car, full details
- 3256880 — car with a full ownership-history timeline
- 94230401 — car with an open manufacturer recall (red banner). Recalls close once performed: re-check the plate shows the banner before submitting, and pick a fresh one from the recalls resource if not.
- 9441873 — personally imported vehicle
- 1442562 — deregistered (scrapped) vehicle
- 0000000 — "not found" state

Camera permission is used only to scan a license plate with on-device text recognition as a faster way to fill the search field; no images are uploaded, and typing the plate works just as well.
Notification permission is only for optional local reminders about the pinned car's annual-inspection date and new recalls. Nothing is collected or transmitted; search history is stored on-device only.

No sign-in is required anywhere in the app.
```
Contact: your first/last name, phone with +972 prefix, marselnaser7@gmail.com. **Sign-In Information: leave "Sign-in required" unchecked.**

---

## Screenshots (you shoot, I clean)

- Simulator: **iPhone 17 Pro Max**, portrait (1320×2868). Only the 6.9" size is required.
- The app opens on the first-run guide. To skip it, launch with `-hasSeenOnboarding YES` (the UI tests do) or tap "דילוג".
- Before shooting, clean the status bar:
  `xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4`
- Use the test plates above, **not your own car's plate**.
- Suggested 5: result page (5970065) · ownership timeline (3256880) · open recall (94230401, verify it is still open) · price/spec section · my-car + widget. Scanner screen only on a real device (simulator camera is black).
- Send me the raw PNGs — I'll remove anything that must not appear (your real plate in "הרכב שלי"/history, device status-bar leftovers) and resize if needed.

---

## Version 1.1 — What's New in This Version
```
מה חדש:
• סיכום לקונה: מה לבדוק לפני שקונים, על סמך הנתונים הרשמיים.
• מצב מגרש: סורקים כמה רכבים ברצף, שומרים רשימה ומשווים ביניהם.
• צריכת דלק משוערת לפי נתוני היצרן.
• תו נכה: מוצג כשקיים לרכב.
• מסך תוצאות חדש: סמל היצרן, רמת הגימור, מצב הטסט והימים שנותרו.
• טווח נסיעה לרכב חשמלי ולפלאג־אין (WLTP).
• סריקת לוחית מהירה יותר.
• עדכון שווי הרכב ידנית, כולל בשיתוף ובדוח ה־PDF.
• דוח PDF בעיצוב חדש.
• מדריך קצר בפתיחה הראשונה ומסך הגדרות.
• תיקוני באגים ושיפורי ביצועים.
```
