English | [한국어](INSTALL.md)

# Installation

Atlarm is in early development. Features and installation steps may change.

## Requirements

- macOS 14 (Sonoma) or later
- An Apple Silicon Mac. The DMG is built for arm64 only. On an Intel Mac,
  [build from source](../README.en.md#building-from-source)
- An Atlassian Cloud account and an API token (see [Creating an API token](#creating-an-api-token))
- The address of your Atlassian site: the `your-site.atlassian.net` part of the address bar when
  you open Jira or Confluence in a browser

## Installing from the DMG

1. Download `Atlarm-<version>.dmg` from [GitHub Releases](https://github.com/ones1kk/atlarm/releases).
   If there is no release yet, [build from source](../README.en.md#building-from-source)
2. Open the DMG and drag `Atlarm.app` into the `Applications` folder
3. Eject the DMG (eject button in the Finder sidebar)
4. Open Atlarm from the Applications folder. The first time, the Gatekeeper warning below appears

Atlarm is a menu bar app, so it has no Dock icon. Once running, a bell icon appears in the menu bar.
If no account is signed in, a sign-in window opens as well. If you cannot see the icon (a full menu bar or the notch can hide it),
open Atlarm again from the Applications folder or Launchpad to get a window with the same content. Closing the window keeps Atlarm running in the menu bar.

### If you see an "unidentified developer" warning

Atlarm is not notarized by Apple yet. The first time you open it after downloading it from the
internet, macOS blocks it with a warning that the developer cannot be verified, or that it cannot
check the app for malware. Open it like this:

1. Close the warning with **Done** (or **Cancel**). Do not click **Move to Trash**
2. Open **System Settings > Privacy & Security**
3. In the **Security** section near the bottom, find a message such as "Atlarm was blocked" and
   click **Open Anyway** next to it
4. In the confirmation that follows, click **Open**, and confirm with your Mac login password or
   Touch ID if asked

You only need to do this once. Menu names and the exact steps may vary by macOS version. The
"blocked" message only shows for a while after you try to open the app, so if you do not see it,
try opening the app once more and check again.

## Creating an API token

Atlarm signs in with your Atlassian site address, account e-mail and an API token.

1. Sign in at <https://id.atlassian.com/manage-profile/security/api-tokens>
2. Click **Create API token**. Do not choose **Create API token with scopes**
3. Give it a recognizable name (e.g. `Atlarm`) and choose an expiry date between 1 and 365 days
4. Copy the token. You cannot see it again after closing the dialog

Whether the notifications API works with scoped tokens has not been verified yet. Use a token
without scopes for now.

When the token expires, Atlarm shows an "Invalid credentials" screen. Create a new token, click
**Sign Out** on that screen and sign in again with the new token. Putting the expiry date in your
calendar helps.

## First sign-in

1. Use the sign-in window that opens on first launch. If you closed it, click the bell icon in the menu bar
2. Enter your site address (e.g. `your-site.atlassian.net`) in **Atlassian site**. Pasting a whole
   address starting with `https://` also works; only the host part is used
3. Enter your Atlassian account e-mail and the API token you copied, then click **Sign In**
4. After signing in, your unread notifications are listed

Atlarm always fetches notifications for this site, because some Atlassian sites return no
notifications at all when no site is given. If you see "Could not find an Atlassian site at this
address", check the address for typos.

Accounts signed in with an earlier version have no site and show a "Site address needed" screen.
Click **Sign Out** and sign in again with your site address.

Only one account is supported for now. The token is stored in the macOS Keychain; account details
(e-mail, name and so on) are stored in the app's preferences.

The first time you run Atlarm after updating or rebuilding it, macOS may ask whether Atlarm may
access its Keychain item. Enter your password and click **Always Allow** so it does not ask again.

## Notification permission

After the first successful sign-in, macOS asks whether to allow notifications from Atlarm. Click
**Allow** to get a banner for each new notification. Notifications that already existed when the
app started are not announced as new.

If you did not allow it, or want to change it later, turn on **Allow notifications** in
**System Settings > Notifications > Atlarm**.

## Launching at login

The app has no setting for this yet. If you want it, add Atlarm yourself to **Open at Login** in
**System Settings > General > Login Items** ("Login Items & Extensions" on some macOS versions).

## Updating

1. Right-click the bell icon in the menu bar and choose **Quit Atlarm**
2. Download the new DMG and drag `Atlarm.app` into the `Applications` folder. If Finder asks,
   click **Replace**
3. Open Atlarm again

Your sign-in is kept. The Gatekeeper warning or the Keychain access prompt may appear again the
first time you open the new version.

## Uninstalling

1. Right-click the bell icon in the menu bar and choose **Quit Atlarm**
2. Move `Atlarm.app` from the Applications folder to the Trash
3. Remove the app preferences (account details)

   ```sh
   defaults delete io.github.ones1kk.atlarm
   ```

4. Remove the API token stored in the Keychain, in either of these ways
   - In the **Keychain Access** app, search for `io.github.ones1kk.atlarm` and delete the item
     (named `io.github.ones1kk.atlarm API token`)
   - In Terminal, run the command below. It removes one item per run, so repeat it until it
     reports that the item could not be found

     ```sh
     security delete-generic-password -s io.github.ones1kk.atlarm
     ```

5. If you like, also revoke the token you used for Atlarm at
   <https://id.atlassian.com/manage-profile/security/api-tokens>
