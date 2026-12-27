// The letters that stand for the signed-in person, in the account button and on their Activity rows.
// Both take them from the session's principal, so they always match. "?" until the session is read.
export const initials = (principal: string | null) => (principal ?? '?').slice(0, 2).toUpperCase();
