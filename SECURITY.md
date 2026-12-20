# Security

Please report security problems privately, not in a public issue. On GitHub, open the **Security** tab of this repository and choose **Report a vulnerability**.

These count as security problems:

- LordMouse presses or types something the user didn't ask for, outside the app in front
- A risky action, such as sending, deleting, paying or quitting, happens without asking first
- Text goes into a password field
- Any data leaves the Mac when no cloud AI is chosen and usage sharing is off, or more than Settings describes otherwise
- Usage counts are sent before the person says yes, or include anything Settings doesn't show
- The stats server at lordmouse.com keeps an IP address or anything else that identifies a person
- A password field's contents are read or sent anywhere
- A screen picture is taken while "Let it see the screen" is off
- A web page or document can make LordMouse act on its own instructions
- Another program can use LordMouse's Claude Code connection without the person agreeing on screen

Only the latest release gets fixes.
