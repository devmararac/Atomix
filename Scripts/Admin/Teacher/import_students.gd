extends Control

signal students_imported

const AUTH_API_URL := "https://atomix-auth-api.atomix-auth.workers.dev"

# ============================================================
# UI REFERENCES
# ============================================================

@onready var browse_button: Button = $PageBackground/Panel/VBoxContainer/HBoxContainer/VBoxContainer/DropPanel/VBoxContainer/BrowseButton
@onready var file_label: Label = $PageBackground/Panel/VBoxContainer/HBoxContainer/VBoxContainer/FileLabel
@onready var preview_rows: VBoxContainer = $PageBackground/Panel/VBoxContainer/HBoxContainer/VBoxContainer2/PreviewPanel/ScrollContainer/PreviewRows
@onready var status_label: Label = $PageBackground/Panel/VBoxContainer/HBoxContainer/VBoxContainer2/StatusLabel
@onready var cancel_button: Button = $PageBackground/Panel/VBoxContainer/Buttons/CancelButton
@onready var import_button: Button = $PageBackground/Panel/VBoxContainer/Buttons/ImportButton
@onready var file_dialog: FileDialog = $FileDialog
@onready var section_option_button: OptionButton = $PageBackground/Panel/VBoxContainer/HBoxContainer/VBoxContainer2/HBoxContainer/OptionButton

@onready var download_template_button: Button = $PageBackground/Panel/VBoxContainer/HBoxContainer/VBoxContainer2/DownloadTemplate

# ============================================================
# DATA
# ============================================================

var imported_students: Array[Dictionary] = []
var is_importing: bool = false
var current_teacher_uid: String = ""
var current_role: String = ""



# ============================================================
# READY
# ============================================================

func _ready() -> void:
	hide()

	current_teacher_uid = str(AuthManager.get_uid())
	current_role = str(await AuthManager.get_user_role()).strip_edges().to_lower()

	if current_role in ["headteacher", "head_teacher", "head teacher"]:
		current_role = "admin"

	print("[ImportStudents] Current role: ", current_role)
	print("[ImportStudents] Current UID: ", current_teacher_uid)

	import_button.disabled = true
	clear_preview()
	show_status("No students loaded.")
	
	if not download_template_button.pressed.is_connected(_on_download_template_pressed):
		download_template_button.pressed.connect(_on_download_template_pressed)
	
	if not file_dialog.file_selected.is_connected(_on_file_selected):
		file_dialog.file_selected.connect(_on_file_selected)

	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.title = "Select Student Master List"
	file_dialog.use_native_dialog = true
	file_dialog.clear_filters()

	file_dialog.add_filter(
		"*.csv,*.xlsx,*.tsv,*.txt",
		"Supported Student Files"
	)

	await _load_sections()


func _load_sections() -> void:
	section_option_button.clear()
	section_option_button.add_item("Select Section")
	section_option_button.disabled = false

	if current_role == "teacher":
		var assigned_sections: Array = await TeacherDataManager.get_current_teacher_sections()

		for section_value in assigned_sections:
			var section_name := ""

			if section_value is Dictionary:
				section_name = str(section_value.get("name", "")).strip_edges()
			else:
				section_name = str(section_value).strip_edges()

			if not section_name.is_empty():
				section_option_button.add_item(section_name)

	elif current_role == "admin":
		var year_id := TeacherDataManager.get_selected_school_year_id()

		if year_id.is_empty():
			await TeacherDataManager.load_school_years()
			year_id = TeacherDataManager.get_selected_school_year_id()

		if year_id.is_empty():
			section_option_button.disabled = true
			show_status("No active school year was found.")
			return

		await TeacherDataManager.load_sections(year_id)

		for section_data in TeacherDataManager.get_sections():
			var section_name := str(section_data.get("name", "")).strip_edges()

			if section_name.is_empty():
				section_name = str(section_data.get("uid", "")).strip_edges()

			if not section_name.is_empty():
				section_option_button.add_item(section_name)

	else:
		section_option_button.disabled = true
		show_status("Your account role is not allowed to import students.")
		return

	if section_option_button.item_count <= 1:
		section_option_button.clear()
		section_option_button.add_item("No Sections Available")
		section_option_button.disabled = true
		show_status("No sections are available for the selected school year.")
	else:
		section_option_button.select(0)



# ============================================================
# BROWSE
# ============================================================

func _on_browse_button_pressed() -> void:
	print("[ImportStudents] Opening student file dialog.")

	file_dialog.popup_centered_ratio(0.7)


# ============================================================
# FILE SELECTED
# ============================================================

func _on_file_selected(path: String) -> void:
	print("[ImportStudents] Selected file: ", path)

	file_label.text = path.get_file()

	clear_preview()
	imported_students.clear()

	import_button.disabled = true

	var extension := path.get_extension().to_lower()

	show_status("Reading " + extension.to_upper() + " file...")

	match extension:
		"csv":
			read_csv_file(path)

		"tsv":
			read_delimited_file(path, "\t")

		"txt":
			read_text_file(path)

		"xlsx":
			read_xlsx_file(path)

		_:
			show_status("Unsupported file type.")
			print("[ImportStudents] Unsupported file: ", extension)


# ============================================================
# READ CSV
# ============================================================

func read_csv_file(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)

	if file == null:
		print("[ImportStudents] Failed to open CSV file.")
		show_status("Unable to open the selected CSV file.")
		return

	var csv_text := file.get_as_text()

	file.close()

	if csv_text.strip_edges().is_empty():
		show_status("The CSV file is empty.")
		return

	parse_csv(csv_text)


# ============================================================
# READ TSV
# ============================================================

func read_delimited_file(path: String, delimiter: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)

	if file == null:
		print("[ImportStudents] Failed to open file.")
		show_status("Unable to open the selected file.")
		return

	var text := file.get_as_text()

	file.close()

	if text.strip_edges().is_empty():
		show_status("The selected file is empty.")
		return

	parse_delimited_text(text, delimiter)


# ============================================================
# READ TXT
# ============================================================

func read_text_file(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)

	if file == null:
		print("[ImportStudents] Failed to open TXT file.")
		show_status("Unable to open the selected TXT file.")
		return

	var text := file.get_as_text()

	file.close()

	if text.strip_edges().is_empty():
		show_status("The TXT file is empty.")
		return

	# Automatically determine whether the TXT file is
	# comma-separated or tab-separated.
	var delimiter := ","

	if text.contains("\t"):
		delimiter = "\t"

	parse_delimited_text(text, delimiter)


# ============================================================
# READ XLSX
# ============================================================

func read_xlsx_file(path: String) -> void:
	print("[ImportStudents] Reading XLSX file: ", path)

	# Godot does not natively provide an XLSX parser.
	#
	# An XLSX file is actually a ZIP archive containing XML files.
	# We extract the workbook data and convert it into the same
	# row/column format used by the CSV importer.
	#
	# This requires the ZIP/XML handling code below.

	var zip := ZIPReader.new()

	var error := zip.open(path)

	if error != OK:
		print("[ImportStudents] Failed to open XLSX ZIP archive: ", error)
		show_status("Unable to read the Excel file.")
		return

	var files := zip.get_files()

	if files.is_empty():
		zip.close()
		show_status("The Excel file contains no data.")
		return

	var shared_strings: Array[String] = []

	if "xl/sharedStrings.xml" in files:
		var shared_data := zip.read_file("xl/sharedStrings.xml")

		shared_strings = parse_shared_strings(shared_data)

	var workbook_path := "xl/workbook.xml"

	if not workbook_path in files:
		zip.close()
		show_status("Invalid Excel workbook.")
		return

	var workbook_data := zip.read_file(workbook_path)

	var sheet_path := find_first_worksheet(zip, files, workbook_data)

	if sheet_path.is_empty():
		zip.close()
		show_status("No worksheet was found in the Excel file.")
		return

	var worksheet_data := zip.read_file(sheet_path)

	zip.close()

	if worksheet_data.is_empty():
		show_status("The Excel worksheet is empty.")
		return

	parse_xlsx_worksheet(
		worksheet_data,
		shared_strings
	)


# ============================================================
# FIND FIRST WORKSHEET
# ============================================================

func find_first_worksheet(
	zip: ZIPReader,
	files: PackedStringArray,
	workbook_data: PackedByteArray
) -> String:

	var workbook_text := workbook_data.get_string_from_utf8()

	var relationship_path := "xl/_rels/workbook.xml.rels"

	if relationship_path in files:
		var relationship_data := zip.read_file(
			relationship_path
		)

		var relationship_text := (
			relationship_data.get_string_from_utf8()
		)

		var sheet_match := RegEx.new()

		sheet_match.compile(
			'target="([^"]+)"'
		)

		var matches := sheet_match.search_all(
			relationship_text
		)

		if not matches.is_empty():
			for match in matches:
				var target := match.get_string(1)

				if target.begins_with("/"):
					target = target.substr(1)

				if not target.begins_with("xl/"):
					target = "xl/" + target

				target = target.replace(
					"xl/xl/",
					"xl/"
				)

				if target in files:
					return target

	# Fallback to the usual first-sheet path.
	if "xl/worksheets/sheet1.xml" in files:
		return "xl/worksheets/sheet1.xml"

	return ""


# ============================================================
# PARSE SHARED STRINGS
# ============================================================

func parse_shared_strings(
	data: PackedByteArray
) -> Array[String]:

	var result: Array[String] = []

	var text := data.get_string_from_utf8()

	var regex := RegEx.new()

	regex.compile(
		"<t[^>]*>(.*?)</t>"
	)

	var matches := regex.search_all(text)

	for match in matches:
		var value := match.get_string(1)

		value = decode_xml(value)

		result.append(value)

	return result


# ============================================================
# PARSE XLSX WORKSHEET
# ============================================================

func parse_xlsx_worksheet(
	data: PackedByteArray,
	shared_strings: Array[String]
) -> void:

	var text := data.get_string_from_utf8()

	var row_regex := RegEx.new()

	row_regex.compile(
		"<row[^>]*>(.*?)</row>"
	)

	var rows := row_regex.search_all(text)

	if rows.is_empty():
		show_status("No Excel rows found.")
		return

	var parsed_rows: Array[Array] = []

	for row_match in rows:

		var row_text := row_match.get_string(1)

		var cell_regex := RegEx.new()

		cell_regex.compile(
			"<c([^>]*)>(.*?)</c>"
		)

		var cells := cell_regex.search_all(
			row_text
		)

		var row_values: Array[String] = []

		for cell_match in cells:

			var attributes := cell_match.get_string(1)

			var cell_body := cell_match.get_string(2)

			var value := parse_xlsx_cell(
				attributes,
				cell_body,
				shared_strings
			)

			row_values.append(value)

		if not row_values.is_empty():
			parsed_rows.append(row_values)

	if parsed_rows.is_empty():
		show_status("No usable Excel data found.")
		return

	parse_student_rows(parsed_rows)


# ============================================================
# PARSE XLSX CELL
# ============================================================

func parse_xlsx_cell(
	attributes: String,
	cell_body: String,
	shared_strings: Array[String]
) -> String:

	var value_regex := RegEx.new()

	value_regex.compile(
		"<v[^>]*>(.*?)</v>"
	)

	var value_matches := value_regex.search_all(
		cell_body
	)

	var raw_value := ""

	if not value_matches.is_empty():
		raw_value = value_matches[0].get_string(1)

	raw_value = decode_xml(raw_value)

	# Shared string cell.
	if attributes.contains('t="s"'):
		var index := int(raw_value)

		if index >= 0 and index < shared_strings.size():
			return shared_strings[index]

		return ""

	# Inline string cell.
	if attributes.contains('t="inlineStr"'):

		var text_regex := RegEx.new()

		text_regex.compile(
			"<t[^>]*>(.*?)</t>"
		)

		var text_match := text_regex.search(
			cell_body
		)

		if text_match:
			return decode_xml(
				text_match.get_string(1)
			)

	return raw_value


# ============================================================
# XML DECODE
# ============================================================

func decode_xml(value: String) -> String:

	return value \
		.replace("&amp;", "&") \
		.replace("&lt;", "<") \
		.replace("&gt;", ">") \
		.replace("&quot;", "\"") \
		.replace("&apos;", "'")


# ============================================================
# DELIMITED TEXT PARSER
# ============================================================

func parse_delimited_text(
	text: String,
	delimiter: String
) -> void:

	var lines := text.split("\n", false)

	if lines.is_empty():
		show_status("No data found.")
		return

	var rows: Array[Array] = []

	for line in lines:

		var cleaned_line := line.strip_edges()

		if cleaned_line.is_empty():
			continue

		var values := parse_delimited_line(
			cleaned_line,
			delimiter
		)

		rows.append(values)

	if rows.is_empty():
		show_status("No usable data found.")
		return

	parse_student_rows(rows)


# ============================================================
# CSV PARSER
# ============================================================


func parse_csv(csv_text: String) -> void:
	var rows: Array[Array] = []
	var lines := csv_text.replace("\r\n", "\n").replace("\r", "\n").split("\n")

	for line in lines:
		if line.strip_edges().is_empty():
			continue

		var parsed_row: Array = parse_csv_line(line)
		rows.append(parsed_row)

	parse_student_rows(rows)

# ============================================================
# STUDENT ROW PARSER
# ============================================================

func parse_student_rows(rows: Array[Array]) -> void:
	imported_students.clear()
	clear_preview()
	import_button.disabled = true

	if rows.is_empty():
		show_status("No student data found.")
		return

	# Normalize the header names.
	var headers: Array[String] = []

	for i in range(rows[0].size()):
		var header := str(rows[0][i]).strip_edges().to_lower()

		# Remove a UTF-8 BOM if the CSV was saved with one.
		header = header.trim_prefix("\uFEFF")

		# Remove quotation marks if they remain around the header.
		header = header.trim_prefix("\"").trim_suffix("\"").strip_edges()

		headers.append(header)

	print("[ImportStudents] Headers detected: ", headers)
	
	print("[ImportStudents] Headers: ", headers)

	var lrn_index := find_header(
		headers,
		["lrn", "student id", "student_id", "student lrn", "id"]
	)

	var first_name_index := find_header(
		headers,
		["first name", "first_name", "firstname"]
	)

	var last_name_index := find_header(
		headers,
		["last name", "last_name", "lastname"]
	)

	if lrn_index == -1:
		show_status("File is missing the LRN column.")
		return

	if first_name_index == -1:
		show_status("File is missing the First Name column.")
		return

	if last_name_index == -1:
		show_status("File is missing the Last Name column.")
		return

	# A section must be selected in the importer UI.
	if section_option_button.disabled or section_option_button.selected <= 0:
		show_status("Please select a section before loading student data.")
		return

	var selected_section := section_option_button.get_item_text(
		section_option_button.selected
	).strip_edges()

	if selected_section.is_empty():
		show_status("Please select a valid section.")
		return
	
	
	# Make sure the school-year list is loaded first.
	if TeacherDataManager.school_years_data.is_empty():
		await TeacherDataManager.load_school_years()

	# Determine the correct school year based on the user's role.
	var school_year_id := ""

	if current_role == "admin":
		# Admin uses the school year selected in the dashboard.
		school_year_id = TeacherDataManager.get_selected_school_year_id()

	elif current_role == "teacher":
		# Teacher uses the school year assigned to their account.
		school_year_id = await TeacherDataManager.get_current_teacher_school_year_id()

	else:
		show_status("Unable to determine the correct school year.")
		return

	if school_year_id.is_empty():
		show_status("Could not determine the assigned school year. Please check the school-year assignment.")
		return

	# Find the display name of the selected school year.
	var school_year := ""

	for year_data in TeacherDataManager.school_years_data:
		if str(year_data.get("uid", "")) == school_year_id:
			school_year = str(year_data.get("name", "")).strip_edges()
			break

	if school_year.is_empty():
		show_status("Could not find the assigned school year. Please refresh the school-year list.")
		return

	print("[ImportStudents] School year ID: ", school_year_id)
	print("[ImportStudents] School year: ", school_year)

	var invalid_count := 0
	var seen_lrns: Dictionary = {}

	for line_index in range(1, rows.size()):
		var values: Array = rows[line_index]

		if values.is_empty():
			continue

		var lrn := get_value(values, lrn_index)
		var first_name := get_value(values, first_name_index)
		var last_name := get_value(values, last_name_index)

		if lrn.is_empty() and first_name.is_empty() and last_name.is_empty():
			continue

		if not _is_valid_lrn(lrn):
			print(
				"[ImportStudents] Invalid 11-digit LRN on row ",
				line_index + 1
			)
			invalid_count += 1
			continue

		if first_name.is_empty() or last_name.is_empty():
			print(
				"[ImportStudents] Missing first or last name on row ",
				line_index + 1
			)
			invalid_count += 1
			continue

		# Do not import the same LRN twice from one file.
		if seen_lrns.has(lrn):
			print(
				"[ImportStudents] Duplicate LRN skipped on row ",
				line_index + 1,
				": ",
				lrn
			)
			invalid_count += 1
			continue

		seen_lrns[lrn] = true

		var email := _generate_student_email(first_name, last_name)
		var password := lrn.left(4) + first_name.strip_edges().replace(" ", "")
		var student_name := first_name + " " + last_name

		if email.is_empty():
			print(
				"[ImportStudents] Could not generate email on row ",
				line_index + 1
			)
			invalid_count += 1
			continue

		if password.length() < 6:
			print(
				"[ImportStudents] Generated password is too short on row ",
				line_index + 1
			)
			invalid_count += 1
			continue

		var student_data: Dictionary = {
			"name": student_name,
			"first_name": first_name,
			"last_name": last_name,
			"student_id": lrn,
			"lrn": lrn,
			"section": selected_section,
			"email": email,
			"password": password,
			"school_year": school_year
		}

		imported_students.append(student_data)

	print("[ImportStudents] Valid students: ", imported_students.size())
	print("[ImportStudents] Invalid rows: ", invalid_count)

	if imported_students.is_empty():
		show_status("No valid student records were found.")
		return

	display_preview()
	import_button.disabled = false

	var message := str(imported_students.size()) + " student(s) ready to import/update."

	if invalid_count > 0:
		message += " " + str(invalid_count) + " invalid row(s) skipped."

	show_status(message)


# ============================================================
# GENERATED STUDENT EMAIL
# Matches the Add Student email-generation rule.
# ============================================================

func _generate_student_email(first_name: String, last_name: String) -> String:
	var first := first_name.strip_edges().to_lower().replace(" ", "")
	var last := last_name.strip_edges().to_lower().replace(" ", "")

	first = _email_name_part(first)
	last = _email_name_part(last)

	if first.is_empty() or last.is_empty():
		return ""

	return first + "." + last + "@gmail.com"


func _email_name_part(value: String) -> String:
	var result := ""

	for i in range(value.length()):
		var character := value.substr(i, 1)
		var code := character.unicode_at(0)

		var is_letter_or_digit := (
			(code >= 97 and code <= 122)
			or (code >= 48 and code <= 57)
		)

		if is_letter_or_digit:
			result += character

	return result


# ============================================================
# LRN VALIDATION
# ============================================================

func _is_valid_lrn(value: String) -> bool:
	if value.length() != 11:
		return false

	for i in range(value.length()):
		var character := value.substr(i, 1)

		if character < "0" or character > "9":
			return false

	return true


# ============================================================
# DELIMITED LINE PARSER
# ============================================================

func parse_delimited_line(
	line: String,
	delimiter: String
) -> Array[String]:

	var result: Array[String] = []

	var current := ""

	var inside_quotes := false

	var i := 0

	while i < line.length():

		var character := line[i]

		if character == "\"":

			if (
				inside_quotes
				and
				i + 1 < line.length()
				and
				line[i + 1] == "\""
			):

				current += "\""

				i += 2

				continue

			inside_quotes = not inside_quotes

		elif (
			character == delimiter
			and
			not inside_quotes
		):

			result.append(
				current.strip_edges()
			)

			current = ""

		else:

			current += character

		i += 1

	result.append(
		current.strip_edges()
	)

	return result


# ============================================================
# CSV LINE PARSER
# ============================================================

func parse_csv_line(
	line: String
) -> Array[String]:

	return parse_delimited_line(
		line,
		","
	)


# ============================================================
# FIND HEADER
# ============================================================

func find_header(
	headers: Array[String],
	names: Array[String]
) -> int:

	for i in range(headers.size()):

		for expected_name in names:

			if headers[i] == expected_name:
				return i

	return -1


# ============================================================
# GET VALUE
# ============================================================

func get_value(
	values: Array,
	index: int
) -> String:

	if index < 0:
		return ""

	if index >= values.size():
		return ""

	return str(
		values[index]
	).strip_edges()


# ============================================================
# DISPLAY PREVIEW
# ============================================================

func display_preview() -> void:
	clear_preview()

	var number := 1

	for student_data in imported_students:
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(0, 48)

		var label := Label.new()
		label.text = (
			str(number)
			+ ". LRN: " + str(student_data["student_id"])
			+ "  |  " + str(student_data["name"])
			+ "  |  Section: " + str(student_data["section"])
			+ "  |  " + str(student_data["email"])
		)

		label.add_theme_color_override(
			"font_color",
			Color(0.965, 0.929, 0.863, 1.0)
		)

		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		panel.add_child(label)
		preview_rows.add_child(panel)

		number += 1



# ============================================================
# CLEAR PREVIEW
# ============================================================

func clear_preview() -> void:

	for child in preview_rows.get_children():
		child.queue_free()


# ============================================================
# STATUS
# ============================================================

func show_status(message: String) -> void:

	status_label.text = message


# ============================================================
# CANCEL
# ============================================================

func _on_cancel_button_pressed() -> void:

	if is_importing:
		return

	print("[ImportStudents] Cancelled.")

	hide()

	imported_students.clear()

	clear_preview()

	file_label.text = "No file selected."

	import_button.disabled = true

	show_status("No students loaded.")


# ============================================================
# IMPORT
# ============================================================

func _on_import_button_pressed() -> void:

	if is_importing:
		return

	if imported_students.is_empty():

		show_status(
			"No students to import."
		)

		return

	
	if section_option_button.disabled or section_option_button.selected <= 0:
		show_status("Please select a section before importing.")
		return


	is_importing = true

	browse_button.disabled = true
	import_button.disabled = true
	cancel_button.disabled = true

	var total := imported_students.size()

	var created_count := 0
	var updated_count := 0
	var unchanged_count := 0
	var failed_count := 0
	
	var verification_sent_count := 0
	var verification_failed_count := 0

	# ========================================================
	# IMPORT EACH STUDENT
	# ========================================================

	for i in range(total):

		var student_data: Dictionary = imported_students[i]

		show_status(
			"Processing student "
			+ str(i + 1)
			+ " of "
			+ str(total)
			+ "..."
		)

		print(
			"[ImportStudents] Processing: ",
			student_data["name"]
		)

		var existing_student := await find_student_by_id(
			student_data["student_id"]
		)

		# ====================================================
		# EXISTING STUDENT
		# ====================================================

		if not existing_student.is_empty():

			var existing_uid := str(
				existing_student.get(
					"uid",
					""
				)
			)

			if existing_uid.is_empty():

				print(
					"[ImportStudents] Existing student has no UID: ",
					student_data["student_id"]
				)

				failed_count += 1

				continue

			print(
				"[ImportStudents] Existing student found: ",
				student_data["student_id"],
				" | UID: ",
				existing_uid
			)

			var update_result := await update_existing_student(
				existing_uid,
				existing_student,
				student_data
			)

			if update_result == "updated":

				updated_count += 1

			elif update_result == "unchanged":

				unchanged_count += 1

			else:

				failed_count += 1

			continue

		# ====================================================
		# NEW STUDENT
		# ====================================================

		print(
			"[ImportStudents] Student ID not found. Creating: ",
			student_data["name"]
		)

		var auth_result := await create_firebase_account(
			student_data["email"],
			student_data["password"]
		)

		if not auth_result.is_empty():

			var uid := str(
				auth_result.get(
					"localId",
					""
				)
			)

			if uid.is_empty():

				print(
					"[ImportStudents] Firebase did not return UID."
				)

				failed_count += 1

				continue

			var firestore_success := await create_student_document(
				uid,
				student_data["name"],
				student_data["student_id"],
				student_data["section"],
				student_data["email"],
				student_data["school_year"]
			)

			if not firestore_success:
				print(
					"[ImportStudents] Firestore creation failed for: ",
					student_data["student_id"]
				)

				failed_count += 1
				continue


			# ====================================================
			# REGISTER STUDENT IN CLOUDFLARE D1
			# ====================================================

			show_status(
				"Registering student "
				+ str(i + 1)
				+ " of "
				+ str(total)
				+ " for LRN login..."
			)

			var student_id_token := str(
				auth_result.get("idToken", "")
			)

			var d1_success := await register_account_in_d1(
				str(student_data["student_id"]),
				student_id_token
			)
			#
			if d1_success:
				created_count += 1

				# ====================================================
				# SEND CUSTOM VERIFICATION EMAIL
				# NEW ACCOUNTS ONLY
				# ====================================================

				show_status(
					"Sending verification email for student "
					+ str(i + 1)
					+ " of "
					+ str(total)
					+ "..."
				)

				var verification_success := await send_student_verification_email(
					uid,
					student_id_token,
					str(student_data["student_id"])
				)

				if verification_success:
					verification_sent_count += 1

					print(
						"[ImportStudents] Verification email sent: ",
						student_data["email"]
					)

				else:
					verification_failed_count += 1

					print(
					"[ImportStudents] WARNING: Student created, "
					+ "but verification email failed: ",
					student_data["email"]
					)

			else:
				print(
					"[ImportStudents] WARNING: Student was created in Firebase "
					+ "and Firestore, but D1 registration failed: ",
					student_data["student_id"]
				)

				failed_count += 1

			continue

		# ====================================================
		# EMAIL ALREADY EXISTS
		# ====================================================

		if await firebase_email_exists(
			student_data["email"]
		):

			print(
				"[ImportStudents] Firebase account already exists: ",
				student_data["email"]
			)

			var existing_email_student := await find_student_by_email(
				student_data["email"]
			)

			if not existing_email_student.is_empty():

				var email_uid := str(
					existing_email_student.get(
						"uid",
						""
					)
				)

				if not email_uid.is_empty():

					var email_update_result := await update_existing_student(
						email_uid,
						existing_email_student,
						student_data
					)

					if email_update_result == "updated":

						updated_count += 1

					elif email_update_result == "unchanged":

						unchanged_count += 1

					else:

						failed_count += 1

				else:

					print(
						"[ImportStudents] Existing email has no UID."
					)

					failed_count += 1

			else:

				print(
					"[ImportStudents] Email exists in Auth but no matching Firestore student was found: ",
					student_data["email"]
				)

				failed_count += 1

		else:

			print(
				"[ImportStudents] Failed to create account: ",
				student_data["email"]
			)

			failed_count += 1

	# ========================================================
	# COMPLETE
	# ========================================================

	is_importing = false

	browse_button.disabled = false
	cancel_button.disabled = false

	var changed_count := created_count + updated_count

	var summary := (
		str(created_count) + " created. "
		+ str(updated_count) + " updated. "
		+ str(unchanged_count) + " unchanged. "
		+ str(failed_count) + " failed."
	)

	if created_count > 0:
		summary += (
			" Verification emails sent: "
			+ str(verification_sent_count)
			+ ". Verification emails failed: "
			+ str(verification_failed_count)
			+ "."
		)

	show_status(summary)

	print("[ImportStudents] Import complete.")
	print("[ImportStudents] Created: ", created_count)
	print("[ImportStudents] Updated: ", updated_count)
	print("[ImportStudents] Unchanged: ", unchanged_count)
	print("[ImportStudents] Failed: ", failed_count)
	print("[ImportStudents] Verification emails sent: ", verification_sent_count)
	print("[ImportStudents] Verification emails failed: ", verification_failed_count)


	# ========================================================
	# ACTIVITY LOG
	# ========================================================

	if changed_count > 0:
		var imported_section := str(
			imported_students[0].get("section", "Unknown Section")
		)

		var imported_school_year := str(
			imported_students[0].get("school_year", "Unknown School Year")
		)

		var activity_details := (
			"Imported student records"
			+ " | Section: " + imported_section
			+ " | School Year: " + imported_school_year
			+ " | Created: " + str(created_count)
			+ " | Updated: " + str(updated_count)
			+ " | Unchanged: " + str(unchanged_count)
			+ " | Failed: " + str(failed_count)
			+ " | Verification Sent: " + str(verification_sent_count)
			+ " | Verification Failed: " + str(verification_failed_count)
		)

		ActivityLogManager.log_activity(
			"Imported Students",
			activity_details,
			"Student Accounts",
			imported_section
		)

		print("[ImportStudents] Activity log recorded.")

	if changed_count > 0:

		students_imported.emit()

		imported_students.clear()

		clear_preview()

		file_label.text = "No file selected."

		import_button.disabled = true

	else:

		import_button.disabled = false


# ============================================================
# CUSTOM STUDENT EMAIL VERIFICATION - RESEND
# ============================================================

func send_student_verification_email(
	student_uid: String,
	student_id_token: String,
	student_id: String
) -> bool:

	var teacher_token := _get_current_id_token().strip_edges()

	if teacher_token.is_empty():
		print("[ImportStudents] ERROR: Teacher ID token missing.")
		return false

	if student_id_token.is_empty():
		print("[ImportStudents] ERROR: Student ID token missing.")
		return false

	if student_uid.is_empty() or student_id.is_empty():
		print("[ImportStudents] ERROR: Student UID or LRN missing.")
		return false

	var http := HTTPRequest.new()
	add_child(http)

	http.timeout = 30.0

	var headers := PackedStringArray([
		"Content-Type: application/json"
	])

	var request_body := {
		"callerIdToken": teacher_token,
		"accountIdToken": student_id_token,
		"studentUid": student_uid,
		"studentId": student_id
	}

	var body := JSON.stringify(request_body)

	var error := http.request(
		AUTH_API_URL + "/send-student-verification-email",
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if error != OK:
		print(
			"[ImportStudents] Verification HTTP request failed to start: ",
			error
		)

		http.queue_free()
		return false

	var response: Array = await http.request_completed

	var response_code: int = response[1]
	var response_body: PackedByteArray = response[3]
	var response_text := response_body.get_string_from_utf8()

	http.queue_free()

	print(
		"[ImportStudents] Verification response code: ",
		response_code
	)

	var json := JSON.new()

	if json.parse(response_text) != OK:
		print("[ImportStudents] Invalid verification endpoint response.")
		print("[ImportStudents] Response: ", response_text)
		return false

	if not json.data is Dictionary:
		print("[ImportStudents] Verification response is not a Dictionary.")
		return false

	var result: Dictionary = json.data

	if response_code < 200 or response_code >= 300:
		print(
			"[ImportStudents] Verification email failed. HTTP: ",
			response_code
		)
		print(
			"[ImportStudents] Worker response: ",
			result
		)
		return false

	if not bool(result.get("success", false)):
		print(
			"[ImportStudents] Worker did not confirm verification email."
		)
		print(
			"[ImportStudents] Response: ",
			result
		)
		return false

	if bool(result.get("alreadyVerified", false)):
		print(
			"[ImportStudents] Account email was already verified."
		)

	print(
		"[ImportStudents] Verification email request successful for LRN: ",
		student_id
	)

	return true


func _get_current_id_token() -> String:
	var auth_data: Dictionary = Firebase.Auth.auth

	if auth_data.is_empty():
		return ""

	if auth_data.has("idtoken"):
		return str(auth_data["idtoken"])

	if auth_data.has("idToken"):
		return str(auth_data["idToken"])

	return ""

# ============================================================
# CLOUDFLARE D1 - REGISTER STUDENT LOGIN
# ============================================================

func register_account_in_d1(
	student_id: String,
	student_id_token: String
) -> bool:

	var teacher_token := _get_current_id_token().strip_edges()

	if teacher_token.is_empty():
		print("[ImportStudents] ERROR: Teacher ID token is missing.")
		return false

	if student_id_token.is_empty():
		print("[ImportStudents] ERROR: Student ID token is missing.")
		return false

	var http := HTTPRequest.new()
	add_child(http)

	var headers := PackedStringArray([
		"Content-Type: application/json"
	])

	var request_body := {
		"callerIdToken": teacher_token,
		"accountIdToken": student_id_token,
		"idNumber": student_id,
		"accountType": "student"
	}

	var body := JSON.stringify(request_body)

	var error := http.request(
		AUTH_API_URL + "/register-account",
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if error != OK:
		print(
			"[ImportStudents] D1 request could not start: ",
			error
		)
		http.queue_free()
		return false

	var response: Array = await http.request_completed

	var response_code: int = response[1]
	var response_body: PackedByteArray = response[3]
	var response_text := response_body.get_string_from_utf8()

	http.queue_free()

	var json := JSON.new()

	if json.parse(response_text) != OK:
		print("[ImportStudents] D1 returned an invalid response.")
		print("[ImportStudents] Response: ", response_text)
		return false

	if response_code != 200:
		print(
			"[ImportStudents] D1 registration failed. HTTP: ",
			response_code
		)
		print("[ImportStudents] Response: ", response_text)
		return false

	if not json.data is Dictionary:
		return false

	var result: Dictionary = json.data

	if not bool(result.get("success", false)):
		print("[ImportStudents] D1 did not confirm registration.")
		print("[ImportStudents] Response: ", response_text)
		return false

	print(
		"[ImportStudents] Student LRN successfully registered in D1: ",
		student_id
	)

	return true

# ============================================================
# FIREBASE AUTH - CREATE ACCOUNT
# ============================================================

func create_firebase_account(
	email: String,
	password: String
) -> Dictionary:

	var http := HTTPRequest.new()

	add_child(http)

	var url: String = (
		"https://identitytoolkit.googleapis.com/v1/accounts:signUp?key="
		+
		FirebaseConfig.FIREBASE_API_KEY
	)

	var headers := PackedStringArray([
		"Content-Type: application/json"
	])

	var body := JSON.stringify({
		"email": email,
		"password": password,
		"returnSecureToken": true
	})

	var error := http.request(
		url,
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if error != OK:

		print(
			"[ImportStudents] HTTP request failed: ",
			error
		)

		http.queue_free()

		return {}

	var response: Array = (
		await http.request_completed
	)

	var response_code: int = response[1]

	var response_body: PackedByteArray = response[3]

	var response_text := (
		response_body.get_string_from_utf8()
	)

	print(
		"[ImportStudents] Firebase Auth response: ",
		response_code
	)

	var json := JSON.new()

	var parse_error := json.parse(
		response_text
	)

	if parse_error != OK:

		print(
			"[ImportStudents] Invalid Firebase response."
		)

		http.queue_free()

		return {}

	var data = json.data

	if response_code != 200:

		print(
			"[ImportStudents] Firebase Auth error: ",
			data
		)

		if data is Dictionary:

			if data.has("error"):

				print(
					"[ImportStudents] Error details: ",
					data["error"]
				)

		http.queue_free()

		return {}

	http.queue_free()

	if data is Dictionary:
		return data

	return {}


# ============================================================
# CHECK IF EMAIL EXISTS
# ============================================================

func firebase_email_exists(
	email: String
) -> bool:

	var http := HTTPRequest.new()

	add_child(http)

	var url: String = (
		"https://identitytoolkit.googleapis.com/v1/accounts:createAuthUri?key="
		+
		FirebaseConfig.FIREBASE_API_KEY
	)

	var headers := PackedStringArray([
		"Content-Type: application/json"
	])

	var body := JSON.stringify({
		"identifier": email,
		"continueUri": "http://localhost"
	})

	var error := http.request(
		url,
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if error != OK:

		print(
			"[ImportStudents] Email existence check failed: ",
			error
		)

		http.queue_free()

		return false

	var response: Array = (
		await http.request_completed
	)

	var response_code: int = response[1]

	var response_body: PackedByteArray = response[3]

	var response_text := (
		response_body.get_string_from_utf8()
	)

	http.queue_free()

	if response_code != 200:
		return false

	var json := JSON.new()

	var parse_error := json.parse(
		response_text
	)

	if parse_error != OK:
		return false

	var data = json.data

	if not data is Dictionary:
		return false

	return bool(
		data.get(
			"registered",
			false
		)
	)


# ============================================================
# FIRESTORE REST - GET ALL STUDENTS
# ============================================================

func get_all_students_rest() -> Array:

	var http := HTTPRequest.new()

	add_child(http)

	var auth_data: Dictionary = Firebase.Firestore.auth

	if auth_data.is_empty():

		print(
			"[ImportStudents] No Firestore authentication."
		)

		Firebase.Auth.login_anonymous()

		var auth_result: Array = (
			await Firebase.Auth.auth_request
		)

		if (
			auth_result.is_empty()
			or
			auth_result[0] != 1
		):

			print(
				"[ImportStudents] Anonymous authentication failed."
			)

			http.queue_free()

			return []

		auth_data = Firebase.Firestore.auth

	if not auth_data.has("idtoken"):

		print(
			"[ImportStudents] Firebase authentication has no idtoken."
		)

		http.queue_free()

		return []

	var project_id := get_firebase_project_id()

	if project_id.is_empty():

		print(
			"[ImportStudents] Could not determine Firebase Project ID."
		)

		http.queue_free()

		return []

	var database_name := "(default)"

	var url := (
		"https://firestore.googleapis.com/v1/projects/"
		+
		project_id
		+
		"/databases/"
		+
		database_name
		+
		"/documents/students"
	)

	var headers := PackedStringArray([
		"Authorization: Bearer "
		+
		str(auth_data["idtoken"]),

		"Content-Type: application/json"
	])

	print(
		"[ImportStudents] REST GET students collection."
	)

	var error := http.request(
		url,
		headers,
		HTTPClient.METHOD_GET
	)

	if error != OK:

		print(
			"[ImportStudents] Firestore REST request failed: ",
			error
		)

		http.queue_free()

		return []

	var response: Array = (
		await http.request_completed
	)

	var response_code: int = response[1]

	var response_body: PackedByteArray = response[3]

	var response_text := (
		response_body.get_string_from_utf8()
	)

	http.queue_free()

	print(
		"[ImportStudents] Firestore REST response: ",
		response_code
	)

	if response_code != 200:

		print(
			"[ImportStudents] Firestore REST error: ",
			response_text
		)

		return []

	var json := JSON.new()

	var parse_error := json.parse(
		response_text
	)

	if parse_error != OK:

		print(
			"[ImportStudents] Invalid Firestore REST response."
		)

		return []

	var data = json.data

	if not data is Dictionary:
		return []

	var documents: Array = data.get(
		"documents",
		[]
	)

	return documents


# ============================================================
# GET FIREBASE PROJECT ID
# ============================================================

func get_firebase_project_id() -> String:

	if Firebase.Firestore._config.has("projectId"):

		return str(
			Firebase.Firestore._config["projectId"]
		)

	var config_script = FirebaseConfig

	if "FIREBASE_PROJECT_ID" in config_script:

		return str(
			config_script.FIREBASE_PROJECT_ID
		)

	if "PROJECT_ID" in config_script:

		return str(
			config_script.PROJECT_ID
		)

	print(
		"[ImportStudents] Firebase Project ID not found."
	)

	return ""


# ============================================================
# FIRESTORE REST VALUE DECODER
# ============================================================

func decode_firestore_value(
	value: Dictionary
):

	if value.has("stringValue"):
		return str(value["stringValue"])

	if value.has("integerValue"):
		return int(value["integerValue"])

	if value.has("doubleValue"):
		return float(value["doubleValue"])

	if value.has("booleanValue"):
		return bool(value["booleanValue"])

	if value.has("nullValue"):
		return null

	if value.has("timestampValue"):
		return str(value["timestampValue"])

	if value.has("referenceValue"):
		return str(value["referenceValue"])

	if value.has("geoPointValue"):
		return value["geoPointValue"]

	if value.has("bytesValue"):
		return str(value["bytesValue"])

	if value.has("arrayValue"):

		var array_result: Array = []

		var array_data: Dictionary = (
			value["arrayValue"]
		)

		var values: Array = array_data.get(
			"values",
			[]
		)

		for item in values:

			if item is Dictionary:

				array_result.append(
					decode_firestore_value(item)
				)

		return array_result

	if value.has("mapValue"):

		var map_result: Dictionary = {}

		var map_data: Dictionary = (
			value["mapValue"]
		)

		var fields: Dictionary = map_data.get(
			"fields",
			{}
		)

		for key in fields.keys():

			var field_value = fields[key]

			if field_value is Dictionary:

				map_result[key] = (
					decode_firestore_value(
						field_value
					)
				)

		return map_result

	return null


# ============================================================
# FIRESTORE REST DOCUMENT DECODER
# ============================================================

func decode_firestore_document(
	document: Dictionary
) -> Dictionary:

	var result: Dictionary = {}

	var fields: Dictionary = document.get(
		"fields",
		{}
	)

	for field_name in fields.keys():

		var field_value = fields[field_name]

		if field_value is Dictionary:

			result[field_name] = (
				decode_firestore_value(
					field_value
				)
			)

	var document_name := str(
		document.get(
			"name",
			""
		)
	)

	if not document_name.is_empty():

		var parts := document_name.split("/")

		if not parts.is_empty():

			result["uid"] = parts[parts.size() - 1]

	return result


# ============================================================
# FIND STUDENT BY STUDENT ID
# ============================================================

func find_student_by_id(
	student_id: String
) -> Dictionary:

	print(
		"[ImportStudents] Searching student ID: ",
		student_id
	)

	var documents := await get_all_students_rest()

	if documents.is_empty():

		print(
			"[ImportStudents] No student documents returned."
		)

		return {}

	var target_id := (
		student_id
		.strip_edges()
	)

	for document in documents:

		if not document is Dictionary:
			continue

		var data := decode_firestore_document(
			document
		)

		var found_id := str(
			data.get(
				"student_id",
				""
			)
		).strip_edges()

		if found_id == target_id:

			print(
				"[ImportStudents] Student found: ",
				student_id,
				" | UID: ",
				data.get(
					"uid",
					""
				)
			)

			return data

	print(
		"[ImportStudents] Student ID not found: ",
		student_id
	)

	return {}


# ============================================================
# FIND STUDENT BY EMAIL
# ============================================================

func find_student_by_email(
	email: String
) -> Dictionary:

	print(
		"[ImportStudents] Searching student email: ",
		email
	)

	var documents := await get_all_students_rest()

	if documents.is_empty():

		print(
			"[ImportStudents] No student documents returned."
		)

		return {}

	var target_email := (
		email
		.strip_edges()
		.to_lower()
	)

	for document in documents:

		if not document is Dictionary:
			continue

		var data := decode_firestore_document(
			document
		)

		var stored_email := str(
			data.get(
				"email",
				""
			)
		).strip_edges().to_lower()

		if stored_email == target_email:

			print(
				"[ImportStudents] Student found by email: ",
				email,
				" | UID: ",
				data.get(
					"uid",
					""
				)
			)

			return data

	print(
		"[ImportStudents] Student email not found: ",
		email
	)

	return {}


# ============================================================
# FIRESTORE REST - PATCH DOCUMENT
# ============================================================

func firestore_patch_document(
	collection_name: String,
	document_id: String,
	data: Dictionary
) -> bool:

	var http := HTTPRequest.new()

	add_child(http)

	var auth_data: Dictionary = Firebase.Firestore.auth

	if auth_data.is_empty():

		Firebase.Auth.login_anonymous()

		var auth_result: Array = (
			await Firebase.Auth.auth_request
		)

		if (
			auth_result.is_empty()
			or
			auth_result[0] != 1
		):

			print(
				"[ImportStudents] Authentication failed."
			)

			http.queue_free()

			return false

		auth_data = Firebase.Firestore.auth

	if not auth_data.has("idtoken"):

		print(
			"[ImportStudents] No Firebase ID token."
		)

		http.queue_free()

		return false

	var project_id := get_firebase_project_id()

	if project_id.is_empty():

		http.queue_free()

		return false

	var url := (
		"https://firestore.googleapis.com/v1/projects/"
		+
		project_id
		+
		"/databases/(default)/documents/"
		+
		collection_name
		+
		"/"
		+
		document_id
	)

	var headers := PackedStringArray([
		"Authorization: Bearer "
		+
		str(auth_data["idtoken"]),

		"Content-Type: application/json"
	])

	var firestore_fields := Utilities.dict2fields(
		data
	)

	var update_mask: Array[String] = []

	for field_name in data.keys():
		update_mask.append(str(field_name))

	var update_mask_query := ""

	for field_path in update_mask:

		if not update_mask_query.is_empty():
			update_mask_query += "&"

		update_mask_query += (
			"updateMask.fieldPaths="
			+
			field_path.uri_encode()
		)

	var url_with_mask := url

	if not update_mask_query.is_empty():
		url_with_mask += "?" + update_mask_query

	var body := JSON.stringify({
		"fields": firestore_fields.fields
	})

	print(
		"[ImportStudents] PATCH ",
		collection_name,
		"/",
		document_id
	)

	var error := http.request(
		url_with_mask,
		headers,
		HTTPClient.METHOD_PATCH,
		body
	)

	if error != OK:

		print(
			"[ImportStudents] PATCH request failed: ",
			error
		)

		http.queue_free()

		return false

	var response: Array = (
		await http.request_completed
	)

	var response_code: int = response[1]

	var response_body: PackedByteArray = response[3]

	var response_text := (
		response_body.get_string_from_utf8()
	)

	http.queue_free()

	print(
		"[ImportStudents] PATCH response: ",
		response_code
	)

	if response_code < 200 or response_code >= 300:

		print(
			"[ImportStudents] PATCH error: ",
			response_text
		)

		return false

	return true


# ============================================================
# UPDATE EXISTING STUDENT
# ============================================================

func update_existing_student(
	uid: String,
	existing_student: Dictionary,
	file_student: Dictionary
) -> String:

	print(
		"[ImportStudents] Updating student: ",
		file_student["student_id"]
	)

	var changed := false

	if str(
		existing_student.get(
			"name",
			""
		)
	) != str(file_student["name"]):

		changed = true

	if str(
		existing_student.get(
			"section",
			""
		)
	) != str(file_student["section"]):

		changed = true

	if str(
		existing_student.get(
			"email",
			""
		)
	) != str(file_student["email"]):

		changed = true

	if str(
		existing_student.get(
			"school_year",
			""
		)
	) != str(file_student["school_year"]):

		changed = true

	if not changed:

		print(
			"[ImportStudents] No new data for: ",
			file_student["student_id"]
		)

		return "unchanged"

	var is_reenrolling := str(existing_student.get("status", "")) == "archived"
	var enrollment_timestamp := int(existing_student.get("enrolled_at", 0))
	var archive_timestamp := int(existing_student.get("archive_at", 0))

	if is_reenrolling or enrollment_timestamp <= 0 or archive_timestamp <= 0:
		enrollment_timestamp = int(Time.get_unix_time_from_system())
		archive_timestamp = SchoolYearManager.get_archive_timestamp(enrollment_timestamp)

	var user_update := {
		"name":
			file_student["name"],

		"email":
			file_student["email"],

		"school_year":
			file_student["school_year"],

		"enrolled_at":
			enrollment_timestamp,

		"archive_at":
			archive_timestamp,

		"role":
			"student",

		"status":
			"active"
	}

	print(
		"[ImportStudents] Updating users document: ",
		uid
	)

	var users_success := await firestore_patch_document(
		"users",
		uid,
		user_update
	)

	if not users_success:

		print(
			"[ImportStudents] Failed to update users document."
		)

		return "failed"

	var student_update := {

		"uid":
			uid,

		"name":
			file_student["name"],

		"email":
			file_student["email"],

		"role":
			"student",

		"student_id":
			file_student["student_id"],


		"section":
			file_student["section"],
			
		"teacher_id":
			current_teacher_uid,

		"school_year":
			file_student["school_year"],

		"enrolled_at":
			enrollment_timestamp,

		"archive_at":
			archive_timestamp,

		"status":
			"active"
	}

	print(
		"[ImportStudents] Updating students document: ",
		uid
	)

	var students_success := await firestore_patch_document(
		"students",
		uid,
		student_update
	)

	if not students_success:

		print(
			"[ImportStudents] Failed to update students document."
		)

		return "failed"
		
	# ========================================================
	# UPDATE LEADERBOARD INFORMATION
	# ========================================================

	var leaderboard_update := {
		"uid": uid,
		"name": file_student["name"],
		"section": file_student["section"],
		"teacher_id": current_teacher_uid,
		"status": "active"
	}

	var leaderboard_success := await firestore_patch_document(
		"leaderboard",
		uid,
		leaderboard_update
	)

	if not leaderboard_success:
		print(
			"[ImportStudents] WARNING: Failed to update leaderboard document."
		)
	else:
		print(
			"[ImportStudents] Leaderboard information updated."
		)

	print(
		"[ImportStudents] Student updated successfully: ",
		file_student["name"]
	)

	return "updated"


# ============================================================
# FIRESTORE CREATE
# ============================================================

func create_student_document(
	uid: String,
	student_name: String,
	student_id: String,
	section: String,
	email: String,
	school_year: String
) -> bool:

	var timestamp := int(
		Time.get_unix_time_from_system()
	)

	var user_data := {

		"name":
			student_name,

		"email":
			email,

		"role":
			"student",
			
		"must_change_password":
			true,

		"status":
			"active",

		"school_year":
			school_year,

		"enrolled_at":
			timestamp,

		"archive_at":
			SchoolYearManager.get_archive_timestamp(timestamp),

		"created_at":
			timestamp,

		"last_active":
			0
	}

	print(
		"[ImportStudents] Creating users document: ",
		uid
	)

	var users_success := await firestore_create_document(
		"users",
		uid,
		user_data
	)

	if not users_success:

		print(
			"[ImportStudents] Failed to create users document."
		)

		return false

	var student_data := {

		"uid":
			uid,

		"name":
			student_name,

		"display_name":
			"",

		"character_id":
			"",

		"email":
			email,

		"role":
			"student",

		"must_change_password":
			true,

		"student_id":
			student_id,
		
		"teacher_id":
			current_teacher_uid,
		
		"section":
			section,

		"school_year":
			school_year,

		"enrolled_at":
			timestamp,

		"archive_at":
			SchoolYearManager.get_archive_timestamp(timestamp),

		"status":
			"active",

		"created_at":
			timestamp,

		"last_active":
			0,

		"progress": {

			"elements_total":
				118,

			"elements_collected":
				0,

			"collected_elements":
				[],

			"overall_percentage":
				0.0
		},

		"lesson_progress":
			{},

		"assessment": {

			"total_assessments":
				0,

			"completed_assessments":
				0,

			"average_score":
				0.0,

			"latest_score":
				0.0
		},

		"battle_stats": {
			"battles_played": 0,
			"battles_won": 0,
			"battles_lost": 0,
			"battles_escaped": 0
		},

		"academic_history":
			{},

		"game_state": {

			"has_save":
				false,

			"current_scene":
				"res://Scenes/Areas/start_map.tscn",
			"player_position": {
				"x":
					0.0,
				"y":
					0.0
			},
			"coins":
				0,
			"active_index":
				0,
			"party":
				[],
			"inventory":
				[],
			"quest_data":
				{}
		}
	}

	print(
		"[ImportStudents] Creating students document: ",
		uid
	)

	var students_success := await firestore_create_document(
		"students",
		uid,
		student_data
	)

	if not students_success:

		print(
			"[ImportStudents] Failed to create students document."
		)

		return false

	print(
		"[ImportStudents] Student document created: ",
		student_name
	)
	
	# ========================================================
	# CREATE LEADERBOARD DOCUMENT
	# ========================================================

	var leaderboard = Firebase.Firestore.collection("leaderboard")

	var leaderboard_data := {
		"uid": uid,
		"name": student_name,
		"section": section,
		"teacher_id": current_teacher_uid,
		"status": "active",

		"elements_collected": 0,
		"elements_total": 118,

		"battles_played": 0,
		"battles_won": 0,
		"battles_lost": 0,
		"battles_escaped": 0,

		"win_rate": 0.0,

		"average_quiz_score": 0.0,
		"completed_quizzes": 0,
		"total_quizzes": 0,

		"overall_score": 0.0
	}

	print(
		"[ImportStudents] Creating leaderboard document..."
	)

	var leaderboard_document: FirestoreDocument = await leaderboard.add(
		uid,
		leaderboard_data
	)

	if leaderboard_document == null:

		print(
			"[ImportStudents] WARNING: Failed to create leaderboard document."
		)

	else:

		print(
			"[ImportStudents] Leaderboard document created."
		)

	return true


# ============================================================
# FIRESTORE REST - CREATE DOCUMENT
# ============================================================

func firestore_create_document(
	collection_name: String,
	document_id: String,
	data: Dictionary
) -> bool:

	var http := HTTPRequest.new()

	add_child(http)

	var auth_data: Dictionary = Firebase.Firestore.auth

	if auth_data.is_empty():

		Firebase.Auth.login_anonymous()

		var auth_result: Array = (
			await Firebase.Auth.auth_request
		)

		if (
			auth_result.is_empty()
			or
			auth_result[0] != 1
		):

			print(
				"[ImportStudents] Authentication failed."
			)

			http.queue_free()

			return false

		auth_data = Firebase.Firestore.auth

	if not auth_data.has("idtoken"):

		http.queue_free()

		return false

	var project_id := get_firebase_project_id()

	if project_id.is_empty():

		http.queue_free()

		return false

	var url := (
		"https://firestore.googleapis.com/v1/projects/"
		+
		project_id
		+
		"/databases/(default)/documents/"
		+
		collection_name
		+
		"?documentId="
		+
		document_id.uri_encode()
	)

	var headers := PackedStringArray([
		"Authorization: Bearer "
		+
		str(auth_data["idtoken"]),

		"Content-Type: application/json"
	])

	var firestore_fields := Utilities.dict2fields(
		data
	)

	var body := JSON.stringify({
		"fields":
			firestore_fields.fields
	})

	var error := http.request(
		url,
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if error != OK:

		print(
			"[ImportStudents] Create document request failed: ",
			error
		)

		http.queue_free()

		return false

	var response: Array = (
		await http.request_completed
	)

	var response_code: int = response[1]

	var response_body: PackedByteArray = response[3]

	var response_text := (
		response_body.get_string_from_utf8()
	)

	http.queue_free()

	print(
		"[ImportStudents] Create document response: ",
		response_code
	)

	if response_code < 200 or response_code >= 300:

		print(
			"[ImportStudents] Create document error: ",
			response_text
		)

		return false

	return true


# ============================================================
# DOWNLOAD STUDENT IMPORT TEMPLATE
# ============================================================
func _on_download_template_pressed() -> void:
	var csv_content := "LRN,First Name,Last Name\n"

	if OS.get_name() != "Android":
		show_status("This feature is available on Android only.")
		return

	var dialog := FileDialog.new()

	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.current_file = "StudentImportTemplate.csv"

	dialog.add_filter("*.csv", "CSV Files", "text/csv")

	add_child(dialog)

	dialog.file_selected.connect(
		func(path: String) -> void:
			var file := FileAccess.open(path, FileAccess.WRITE)

			if file == null:
				print("[ImportStudents] Save failed: ", FileAccess.get_open_error())
				show_status("Failed to save template.")
				dialog.queue_free()
				return

			file.store_string(csv_content)
			file.close()

			print("[ImportStudents] Saved to: ", path)
			show_status("Student template saved successfully!")

			dialog.queue_free()
	)

	dialog.canceled.connect(
		func() -> void:
			print("[ImportStudents] Save cancelled.")
			dialog.queue_free()
	)

	dialog.popup_centered()
