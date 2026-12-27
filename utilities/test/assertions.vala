// SPDX-License-Identifier: GPL-3.0-or-later
public void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

public void yes (bool ok, string what) { if (!ok) error ("%s", what); }
