------------------------------------------------------------------
-- Setting
------------------------------------------------------------------
-- 1 = Off
-- 2 = Transparency
-- 3 = Adaptive
-- 4 = Noise Cancellation
------------------------------------------------------------------
on run argv
	set targetCheckboxIndex to 3 -- Noise Mode
	if (count of argv) > 0 then set targetCheckboxIndex to (item 1 of argv) as integer
	
	tell application "System Events"
		tell process "ControlCenter"
			------------------------------------------------------------------
			-- Step 1: Open Window
			------------------------------------------------------------------
			if not (exists scroll area 1 of group 1 of window 1) then
				perform action "AXPress" of my soundMenuItem()
				repeat 30 times
					if exists scroll area 1 of group 1 of window 1 then exit repeat
					delay 0.1
				end repeat
			end if
			
			------------------------------------------------------------------
			-- Step 2: Scan and Click
			------------------------------------------------------------------
			set failure to ""
			try
				set theArea to scroll area 1 of group 1 of window 1
				set triangle to first UI element of theArea whose role is "AXDisclosureTriangle"
				if value of triangle is 0 then
					perform action "AXPress" of triangle
					delay 0.3
				end if
				
				set foundTriangle to false
				set foundHeading to false
				set checkboxCount to 0
				repeat with el in (UI elements of theArea)
					set elRole to role of el
					if elRole is "AXDisclosureTriangle" then set foundTriangle to true
					if foundTriangle and elRole is "AXHeading" then set foundHeading to true
					if foundHeading and elRole is "AXCheckBox" then
						set checkboxCount to checkboxCount + 1
						if checkboxCount is targetCheckboxIndex then
							perform action "AXPress" of el
							exit repeat
						end if
					end if
				end repeat
			on error errMsg
				key code 53
				return "Failed: " & errMsg
			end try
		end tell
		
		------------------------------------------------------------------
		-- Step 3: Cleanup
		------------------------------------------------------------------
		delay 0.1
		key code 53
	end tell
end run

on soundMenuItem()
	tell application "System Events"
		try
			repeat with g in groups of menu bar 1 of process "MenuBarAgent"
				set mi to menu bar item 1 of g
				if value of attribute "AXIdentifier" of mi is "com.apple.menuextra.sound" then return mi
			end repeat
		end try
		try
			return first menu bar item of menu bar 1 of process "ControlCenter" whose description is "Sound"
		end try
	end tell
	error "The Sound icon cannot be found."
end soundMenuItem
