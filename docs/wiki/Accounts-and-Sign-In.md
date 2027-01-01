# Accounts and sign-in

## What an account is

`Accounts/Account.swift`: `host`, `username` (nil for a guest), `personID`, `displayName`,
`avatarURL`, `apiVersion` and `addedAt`. The id is `name@host` (lower-cased name) or
`guest@host`.

- The list and the active id live in UserDefaults (`AccountList`). Only hosts that are
  already clean are kept, because clients build URLs from them.
- **Tokens never go into that list.** `KeychainTokenStore` keeps them as generic passwords
  under the service `com.openlemmy.app.tokens`, with
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. They never sync to iCloud and never go
  to another device through a backup.
- Several accounts can be signed in at once, also on the same instance. Switching is
  instant: hold the You tab, or use the accounts sheet on the You tab.
- "Incognito" browsing is a guest account on an instance. The app calls it that because it is
  not an account on that instance.

## Onboarding

`Features/Onboarding/OnboardingFlow.swift`: Welcome → pick an instance → instance detail →
sign in or sign up. The same flow opens as a sheet for "Add account", where it starts at the
instance picker.

- **Welcome** offers the Tor switch *before any instance is contacted*, because even the
  instance list is a request. "Look around" reads All on lemmy.world as a guest, the largest
  instance, so All has the most in it. Guests never see NSFW. Under the buttons it says that
  continuing means agreeing to the terms and the privacy policy, with links to both.
- **Instance picker.** `Instances/InstanceDirectory.swift` is a hand-picked list of hosts,
  each with a blurb, a category (general, tech, regional, interest) and its languages. The
  live numbers and sign-up mode come from each instance at display time
  (`InstancePreviews`), so the list only needs hosts. See [[Maintenance]].

## Signing in with a password

`LoginView` → `AppModel.login(host:username:password:totp:)`.

- **2FA.** If the server answers `missing_totp_token`, the code field appears and the user
  signs in again with the code.
- A server that wants the email verified or the application approved first returns
  `LoginOutcome.pending(text)`, which is shown as it is.
- `enter(...)` stores the token in the Keychain *before* the account is added and made active.
- **Forgot password** (`ForgotPasswordView`): ask for the email, then paste the link from the
  mail. Mail apps copy a link as a URL, as text or as both, so all three are accepted. The new
  password is checked on the phone first, because the instance uses up the reset code even
  when it then refuses the password. Lemmy 1.0 never says whether an address is known.

## Signing in through another service (OAuth, Lemmy 1.0)

`Features/Onboarding/OAuthSignInView.swift` and `Models/OAuth.swift`.

- The instance lists its providers (`InstanceInfo.oauthProviders`). Only https authorization
  endpoints are accepted.
- Every try is a new `OAuthAttempt` with its own random `state`, and a PKCE `codeVerifier`
  when the provider uses PKCE. The service accepts each code only once.
- The service's page opens in a `WKWebView` with a **non-persistent data store**: a private
  cookie jar for that one sheet. A second trip, after Lemmy asked for a username, then does
  not ask for the password again. Everything is gone when the sheet closes.
- The web view allows https pages only: no app links, phone numbers or plain http. It
  **never loads the way back**. The redirect to the instance's `/oauth/callback` is caught,
  the code is taken out, `state` is checked, and the page stops.
- The code then goes to the instance (`signIn(with:on:)`). Lemmy may answer:
  - `registration_username_required`: ask for a name for the new account;
  - `registration_application_answer_required`: ask for the answer too, together with the
    name, so the service's page opens only once more;
  - `missing_totp_token`: ask for the 2FA code.
- **With Tor on, OAuth is not offered at all.** WebKit has been shown to leak the real address
  past an app's proxy. If Tor is switched on while the sheet is open, the sheet stops.
- The OAuth flow has been tested only against the fake OIDC service of the local test server,
  never with a real provider. This was the owner's choice. See [[Testing]].

## Signing up

`SignUpView` → `AppModel.signUp(on:_:)`. The form asks only for what that instance needs:
email if required, an application answer, an invite code, and a captcha.

- **Random username generator** (`UsernameGenerator` in the kit). It is offered because the
  same name on several instances ties the accounts together. The screen gives this as advice,
  not a switch: the app cannot make an account private by itself.
- **Captcha** (`CaptchaModel`): picture and sound. The sound plays with the ringer off too,
  because it was asked for by hand. The captcha is loaded before submitting, because a failed
  sign-up uses it up. The app never solves captchas.
- Outcomes: `signedIn`, `waiting(verifyEmail:approval:)` (`SignUpDoneView` says what is
  left), or `signInAgain` when the account exists but the login could not be stored.
- **Once the server has made the account, nothing may look like a failed sign-up.** A storage
  problem after that point is reported as "sign in again", not as an error.

## The login on this device

- **Change password** (`ChangePasswordView`): Lemmy ends every login when the password changes
  and returns a new token. The app stores that token, so only *other* devices are signed out.
  The work is not tied to the view, so the new token is stored even if the sheet goes away.
- **Signed-in devices** (`SignedInDevicesView`, `LoginSession`): Lemmy lists logins but cannot
  end a single one. The current device is found by matching the token's `iat` (issued-at) to
  the list. The way out offered is changing the password.
- **Two-factor** (`TwoFactorView`): the setup shows a QR code, a link and the key as text. 2FA
  stays off until the instance accepts a code from the authenticator. The sheet cannot be
  swiped away by mistake, since the key may already be in the authenticator.
  - A copied key stays on this device only (no Universal Clipboard) and leaves the clipboard
    after two minutes.
  - If the answer to the switch is lost, the app asks the instance what it has now, rather than
    show the wrong state.
- **Invites** (Lemmy 1.0, `InvitesView`): new links are for one person and one week, so a link
  that gets around can do little harm.

## Signing out and deleting

`AppModel.signOut(_:)`:

1. It tells the instance to end the login. This works for an inactive account too: Lemmy cannot
   end a login later without its token.
2. It deletes pictures uploaded for that account's drafts, which would otherwise stay on the
   instance with nothing pointing to them, and then the drafts.
3. It deletes the token, the message archive with its key, the secret word for hidden chats,
   the list of erased comments and the NSFW preferences.
4. It removes the account and switches to another one, or back to onboarding.

At launch, `forgetRemovedAccounts()` deletes tokens and message archives of any account that
is no longer in the list, in case the app was closed half way through a sign-out.

**Account deletion** (`DeleteAccountView`) is required by App Review guideline 5.1.1(v). It
asks for the password and whether to delete the content too, then calls the server and forgets
the account here.

## Guests

A guest can read but not vote, save, comment or message. `AppModel.requireSignIn()` is called
before every such action. For a guest it shows a sheet offering to sign in, to any instance.
The You tab for a guest explains honestly that some instance has to serve the posts.
