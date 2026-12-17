# App Store submission: מספר רכב (₪10)

Bundle ID: `il.misparrechev.app` · Version 1.1 (3) · iPhone only · Hebrew

Version 1.0 (2) is live. The first-submission setup (agreement, price, privacy answers, category, age rating) is done and is not repeated here.

## Steps for version 1.1

1. **Upload the build.** Run `xcodegen generate`. Open `MisparRechev.xcodeproj`. Select "Any iOS Device (arm64)". Product ▸ Archive ▸ Distribute App ▸ App Store Connect ▸ Upload. Wait for Apple's email that the build finished processing.
2. **Create the version.** App Store Connect ▸ the app ▸ "+" next to "iOS App" ▸ `1.1`.
3. **Name.** App Information ▸ Hebrew localization ▸ Name and Subtitle from below. Add an English (U.K.) localization with the same name and subtitle. The new name goes live when Apple approves 1.1.
4. **Version page.** Paste What's New, Promotional Text, Description and both keyword lines from below.
5. **Screenshots.** Delete the 1.0 screenshots under "6.9-inch Display". Drag in `01` to `08` from `docs/AppStoreAssets/screenshots-6.9/`, in that order.
6. **Header and search results images.** Product Page Information ▸ "Header and Search Results" tab. Drag `docs/AppStoreAssets/header-3840x1646.png` into "Header" and `docs/AppStoreAssets/search-results-3840x2560.png` into "Search Results".
7. **Build.** "Add Build" ▸ build 3.
8. **App Review Information.** Paste the notes below. Check first that plate `94230401` still shows the recall banner.
9. **Save ▸ Add for Review ▸ Submit for Review.**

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
מקלידים מספר רכב או סורקים לוחית ורואים טסט, ריקולים, בעלויות, קילומטראז' והערכת שווי. חדש בגרסה: סיכום לקונה וסריקה במגרש. בלי פרסומות ובלי חשבון.
```

### Description
```
בודקים רכב לפי מספר הרישוי שלו. מקלידים את המספר או סורקים את הלוחית במצלמה, והאפליקציה מציגה את הנתונים הרשמיים של משרד התחבורה.

מה רואים בדוח
• יצרן, דגם, שנת ייצור, צבע ורמת גימור
• תוקף הטסט ורישיון הרכב, וכמה ימים נותרו
• ריקולים פתוחים
• היסטוריית בעלויות וקילומטראז'
• מפרט: כוח סוס, תיבת הילוכים, הנעה, כריות אוויר ומערכות בטיחות
• רמת אבזור בטיחותי וקבוצת זיהום
• מחיר המחירון של הרכב כחדש והערכת שווי כמשומש
• טווח נסיעה לרכב חשמלי ולפלאג־אין
• צריכת דלק מחושבת
• תו נכה, כשיש לרכב
• רכב שירד מהכביש (ביטול סופי)

סיכום לקונה
לפני קנייה של רכב יד שנייה האפליקציה מסכמת מה כדאי לבדוק: ריקול פתוח, טסט שפג, קילומטראז' שנתי גבוה, הרבה בעלים, רכב שהיה בליסינג או בהשכרה, יבוא אישי. הסיכום נשען רק על הנתונים הפתוחים. תאונות, שעבודים וגניבות לא מופיעים בהם, והאפליקציה אומרת זאת.

הערכת שווי
ההערכה מתחילה ממחיר המחירון של הרכב כחדש ויורדת לפי גיל, קילומטראז', מספר בעלים ושימוש קודם. כשמשהו מעלה או מוריד את השווי, הפירוט מוצג על המסך. זו הערכה בלבד. אפשר להזין במקומה שווי שמצאתם במחירון, והוא יופיע גם בדוח ה־PDF ובשיתוף. מספר הרכב מועתק ללוח אחרי כל חיפוש, כך שאפשר להדביק אותו באפליקציית מחירון בלי להקליד שוב.

סריקה במגרש
במגרש רכבים סורקים לוחית אחרי לוחית. כל רכב נכנס לרשימה שמורה עם הסיכום והשווי שלו, ואפשר להשוות בין שניים.

הרכב שלי
מסמנים את הרכב שלכם בכוכב ומוסיפים ווידג'ט למסך הבית שמראה כמה ימים נותרו עד הטסט. האפליקציה שולחת תזכורת 30 ו־7 ימים לפני שהטסט פג, והתראה כשנפתח ריקול חדש.

עוד
• חיפושים אחרונים נשמרים במכשיר ונפתחים גם בלי אינטרנט
• השוואה בין שני רכבים זה לצד זה
• ייצוא הדוח ל־PDF ושיתוף
• חיפוש דרך Siri וקיצורי דרך

מקור הנתונים ופרטיות
הנתונים מגיעים ממאגרי המידע הפתוחים של ממשלת ישראל (data.gov.il). טווח הנסיעה החשמלי מגיע ממאגרי רישוי פתוחים באירופה ומנתוני יבואנים. האפליקציה פרטית ואינה קשורה למשרד התחבורה. היא לא אוספת מידע אישי. אין חשבון, אין פרסומות ואין מעקב.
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
Marketing URL is optional. Leave it empty.

### App Review Information → Notes
Where: version page → scroll to **App Review Information** → "Notes" box.
```
This app looks up Israeli vehicles by their license-plate number using Israel's official open-government-data portal (data.gov.il). All displayed data is public government data. The API is free and key-less: no login, no account, no server of our own. For electric cars the app also reads the range of the model from a bundled table and, for models missing from it, from the European Environment Agency's public data service. That request carries only the model's name, year and motor power, never the plate or anything about the user.

The app is in Hebrew (RTL) and targets the Israeli market only.

To test, type any of these real plate numbers in the search field:
- 5970065: private car, full details
- 3256880: car with a full ownership-history timeline
- 94230401: car with an open manufacturer recall (red banner)
- 9441873: personally imported vehicle
- 1442562: deregistered (scrapped) vehicle
- 1005937: car with a disabled-parking permit
- 0000000: "not found" state

New in 1.1: a buyer's summary on the report, a value estimate with its calculation, and "lot mode" (the "סריקה במגרש" row on the search screen), which scans several plates in a row into a saved list. Lot mode needs a camera; on a device without one, plates can be typed in.

Camera permission is used only to scan a license plate with on-device text recognition as a faster way to fill the search field; no images are uploaded, and typing the plate works just as well.
Notification permission is only for optional local reminders about the pinned car's annual-inspection date and new recalls. Nothing is collected; search history is stored on-device only.

No sign-in is required anywhere in the app.
```
Contact: your first/last name, phone with +972 prefix, your email. **Sign-In Information: leave "Sign-in required" unchecked.**

Recalls close once performed. If `94230401` no longer shows the banner, pick a fresh plate from the recalls resource and replace it in the notes.

---

## Header and search results images

Both are in `docs/AppStoreAssets/`, PNG, no transparency:

- `header-3840x1646.png`: the product page header (21:9).
- `search-results-3840x2560.png`: the search results image (3:2).

`docs/AppStoreAssets/render.swift` draws them. Edit it and re-run it to change the images.

---

## Screenshots

Ready in `docs/AppStoreAssets/screenshots-6.9/` (1320×2868, light mode except 05, test plates only):

1. `01-summary.png`: report with the buyer's summary (5970065)
2. `02-scanner.png`: the camera scanner reading a plate, with the "זה המספר?" card (a stock photo of a car with plate 11-111-11, see below; caption "סורקים מספר רכב, מקבלים תשובה" from `DemoScannerCaption`)
3. `03-history.png`: ownership timeline (3256880)
4. `04-recall.png`: open recall (94230401)
5. `05-widget.png`: the "הרכב שלי" widget alone on an empty home screen, dark mode (5970065)
6. `06-lot-mode.png`: lot mode with 3 cars
7. `07-specs.png`: the מפרט tab with specs and safety systems (3256880, no recall)
8. `08-my-car.png`: the search screen with the "הרכב שלי" card (5970065)

To retake them:

1. Uninstall the app from the 6.9" simulator, so no history or pinned car shows. Run `xcrun simctl ui booted appearance light`.
2. Run `xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3`.
3. Run `xcodebuild test -scheme MisparRechev -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MisparRechevUITests/ScreenshotTests/testAppStore11 -resultBundlePath shots.xcresult` for 01, 03, 04, 06 and 07 (attachments `as-1-summary`, `as-2-history`, `as-3-recall`, `as-5-lot`, `as-6-specs`).
4. Uninstall the app again. Run the same command with `testExtraScreens` for 08 (`09-mycar`). It also puts the widget on the home screen.
5. For 05: shut the simulator down. In its `data/Library/SpringBoard/IconState.plist`, keep only the widget in the first `iconLists` page, move the rest to a second page and empty `buttonBar`. Back the file up first. Boot, set dark mode, run `xcrun simctl io booted screenshot 05-widget.png`, then restore the backup. Remove the alpha channel (App Store Connect rejects it): `sips -s format jpeg` and back to `png`.
6. For 02: run the same command with `testScannerDemo` (`as-2-scanner`). It launches with `-demoScanner YES`, a Debug-only switch that shows `docs/AppStoreAssets/scanner-car.jpg` instead of the black simulator camera.
7. Run `xcrun xcresulttool export attachments --path shots.xcresult --output-path shots`.

The live scanner works only on a real device (the simulator camera is black); 02 uses a photo: `scanner-car.jpg` is the Unsplash photo FrKX2BwYgFE by Hyundai Motor Group (Unsplash License: free commercial use, no credit needed). `edit_car.swift` removed its maker badges and drew the Israeli plate 11-111-11 over the original plate: `swift docs/AppStoreAssets/edit_car.swift <original.jpg> scanner-car.jpg`, original from `https://unsplash.com/photos/FrKX2BwYgFE/download?w=2400`.

---

## Version 1.1: What's New in This Version
```
מה חדש:
• סיכום לקונה: מה לבדוק לפני שקונים, כולל מספר הבעלים והקילומטראז' השנתי, על סמך הנתונים הרשמיים.
• הערכת שווי מפורטת: מתחשבת בגיל הרכב, בקילומטראז', במספר הבעלים ובשימוש קודם, ומציגה מה השפיע על המחיר.
• סריקה במגרש: סורקים כמה רכבים ברצף, שומרים רשימה ומשווים ביניהם.
• מסך תוצאות קצר יותר: שלוש לשוניות (סיכום, היסטוריה, מפרט), סמל היצרן, רמת הגימור והימים שנותרו לטסט.
• טווח נסיעה חשמלי לכמעט כל רכב חשמלי ופלאג־אין.
• צריכת דלק משוערת, מחושבת מנתוני הפליטה של הדגם.
• תו נכה: מוצג כשקיים לרכב.
• סריקת לוחית מהירה יותר.
• עדכון שווי הרכב ידנית, כולל בשיתוף ובדוח ה־PDF.
• דוח PDF בעיצוב חדש.
• מדריך קצר בפתיחה הראשונה ומסך הגדרות.
• תיקוני באגים.
```
