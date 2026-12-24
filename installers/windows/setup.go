package main

// Keep the Windows dialog flow testable without opening a real game or UI.
const (
	yes = 6
	no  = 7

	chooseAction = 0x23  // Yes/No/Cancel
	confirm      = 0x124 // Yes/No, default No
	askLoader    = 0x133 // Yes/No/Cancel with warning, default No
)

func setup(root string, files map[string][]byte, remove bool, ask func(string, uintptr) uintptr, findGame func() (string, error)) (string, error) {
	s, err := inspect(root, files)
	if err != nil {
		return "", err
	}
	if s.installed() && !remove {
		prompt := "Obelisk Pilot is already installed."
		if s.legacy {
			prompt = "These files match an older Windows installer. Choose Cancel if you installed Pilot another way."
		} else if s.previous.Format == removingFormat {
			prompt = "Uninstall was interrupted. Choose No to finish removal or Yes to reinstall."
		} else if s.previous.Format == pendingFormat {
			prompt = "Setup was interrupted. Choose Yes to resume."
		}
		switch ask(prompt+"\n\nYes — Update or repair without a backup.\nNo — Uninstall.\nCancel — Leave everything unchanged.", chooseAction) {
		case yes:
		case no:
			remove = true
		default:
			return "", nil
		}
	}
	if !remove {
		game, err := findGame()
		if err != nil || game == "" {
			return "", err
		}
		return install(root, game, files)
	}
	if !s.installed() {
		return noInstallation, nil
	}
	prompt := "Remove unchanged Obelisk Pilot files?\n\nEdited files, other mods, saves, settings and results will stay in place."
	if s.legacy {
		prompt += "\n\nOnly continue if you used the previous Windows installer. Lovely will stay in place."
	}
	if ask(prompt, confirm) != yes {
		return "", nil
	}

	var game string
	if s.previous.LoaderGame != "" && !s.sharedLoader() {
		choice := ask("Also remove the Lovely loader installed by Pilot?\n\nOther Windows accounts or mod manager profiles may need it.\n\nYes — Remove Pilot and its verified loader.\nNo — Remove Pilot only (recommended).\nCancel — Leave everything unchanged.", askLoader)
		switch choice {
		case yes:
			game, err = findGame()
			if err != nil || game == "" {
				return "", err
			}
		case no:
		default:
			return "", nil
		}
	}
	return uninstall(root, game, files, game != "")
}
