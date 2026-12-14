 # Player tournament experience

The Flutter player app exposes **Tournaments** from the home screen.

## Player flow
1. Browse published tournaments and inspect format, start time, registration deadline, capacity and time control.
2. Open tournament details and register while registration is open. A player can withdraw while still in the registered state and before the tournament starts.
3. Once the organizer starts the tournament, view generated rounds and pairings.
4. Open a pairing's linked game directly in the existing online chess screen. The game still uses the authenticated game API and live Socket.IO connection.
5. Review standings as completed game results are recorded.

## API additions
- GET /tournaments/:id/registration returns the signed-in player's registration state.
- Existing tournament list/detail, registration and withdrawal endpoints support discovery and registration.
- Authenticated rounds and standings endpoints feed the tournament detail view.

## Boundaries
- Tournament discovery and match details require a signed-in player because the mobile API client uses the authenticated session.
- No entry-fee collection, prize payments, or cash-value wallet activity is exposed.
- The detail page displays tournament-wide pairings. Only the signed-in player assigned to a pairing can launch that game from the list; other boards remain visible but locked. Push notifications and a dedicated next-board summary remain future improvements.
- The app has not yet been compiled or exercised against a live API/database in this phase.
