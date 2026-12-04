extends Node

signal login_success(user_data)
signal login_failed(message)

signal signup_success(user_data)
signal signup_failed(message)

# Emitted ONLY when Firebase restores a previously saved
# authentication session.
signal session_restored(user_data)

signal email_verification_status_received(is_verified: bool)
signal account_data_received(email: String, is_verified: bool)
signal email_verification_send_completed(success: bool, result: Dictionary)
signal worker_email_request_completed(success: bool, result: Dictionary)

var current_user: Dictionary = {}
var user_uid: String = ""
var current_role: String = ""

# Latest account information retrieved from Firestore.
var current_account_profile: Dictionary = {}

# Latest email information retrieved from Firebase Authentication.
var current_firebase_email: String = ""
var current_email_verified: bool = false

signal account_profile_refreshed(profile: Dictionary)

var account_setup_required: bool = false

const AUTH_API_URL := "https://atomix-auth-api.atomix-auth.workers.dev"

var auth_api_request: HTTPRequest
var verification_email_request: HTTPRequest
var pending_login := false


func _ready() -> void:
	
	auth_api_request = HTTPRequest.new()
	auth_api_request.name = "AuthAPIRequest"
	add_child(auth_api_request)

	auth_api_request.request_completed.connect(_on_auth_api_request_completed)
	
	
	# Dedicated request for custom verification emails
	verification_email_request = HTTPRequest.new()
	verification_email_request.name = "VerificationEmailRequest"
	add_child(verification_email_request)
	verification_email_request.request_completed.connect(
		_on_verification_email_request_completed
	)
	
	
	if Firebase.Auth == null:
		push_error("Firebase.Auth is null!")
		return

	if not Firebase.Auth.login_succeeded.is_connected(_on_login_success):
		Firebase.Auth.login_succeeded.connect(_on_login_success)

	if not Firebase.Auth.login_failed.is_connected(_on_login_failed):
		Firebase.Auth.login_failed.connect(_on_login_failed)

	if not Firebase.Auth.signup_succeeded.is_connected(_on_signup_success):
		Firebase.Auth.signup_succeeded.connect(_on_signup_success)

	if not Firebase.Auth.signup_failed.is_connected(_on_signup_failed):
		Firebase.Auth.signup_failed.connect(_on_signup_failed)

	if not Firebase.Auth.userdata_received.is_connected(_on_userdata_received):
		Firebase.Auth.userdata_received.connect(_on_userdata_received)
		
	if Firebase.Auth.has_signal("account_verification_completed"):
		if not Firebase.Auth.account_verification_completed.is_connected(_on_account_verification_completed):
			Firebase.Auth.account_verification_completed.connect(_on_account_verification_completed)
			
	if Firebase.Auth.has_signal("password_change_completed"):
		if not Firebase.Auth.password_change_completed.is_connected(_on_password_change_completed):
			Firebase.Auth.password_change_completed.connect(_on_password_change_completed)

	if Firebase.Auth.has_signal("token_refresh_succeeded") and not Firebase.Auth.token_refresh_succeeded.is_connected(_on_token_refresh_succeeded):
		Firebase.Auth.token_refresh_succeeded.connect(_on_token_refresh_succeeded)

	if Firebase.Auth.has_signal("logged_out") and not Firebase.Auth.logged_out.is_connected(_on_logged_out):
		Firebase.Auth.logged_out.connect(_on_logged_out)
	
	

func login(identifier: String, password: String) -> void:
	if pending_login:
		return

	if identifier.strip_edges().is_empty() or password.is_empty():
		login_failed.emit("Please enter your email or LRN/ID and password.")
		return

	pending_login = true

	var request_body := {
		"identifier": identifier.strip_edges(),
		"password": password
	}

	var headers := [
		"Content-Type: application/json"
	]

	var body := JSON.stringify(request_body)

	var error := auth_api_request.request(
		AUTH_API_URL + "/login",
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if error != OK:
		pending_login = false
		login_failed.emit("Unable to send login request.")


func signup(email: String, password: String) -> void:
	Firebase.Auth.signup_with_email_and_password(email, password)


func _on_login_success(auth_result: Dictionary) -> void:
	current_account_profile.clear()
	current_firebase_email = ""
	current_email_verified = false
	_set_auth_state(auth_result)
	Firebase.Auth.save_auth(auth_result)

	print("[AuthManager] Firebase login succeeded.")
	print("[AuthManager] UID: ", user_uid)

	# ------------------------------------------------------------
	# CHECK WHETHER THIS WAS A RESTORED SESSION
	# ------------------------------------------------------------
	if FirebaseManager.is_restoring_saved_session():
		print("[AuthManager] Existing session restored.")
		print("[AuthManager] Emitting session_restored.")

		session_restored.emit(auth_result)

		return

	# ------------------------------------------------------------
	# NORMAL MANUAL LOGIN
	# ------------------------------------------------------------
	print("[AuthManager] Manual login detected.")
	print("[AuthManager] Emitting login_success.")

	login_success.emit(auth_result)


func _on_login_failed(code, message) -> void:
	print("[AuthManager] Login failed: ", code, " - ", message)

	login_failed.emit(message)


func _on_signup_success(auth_result: Dictionary) -> void:
	_set_auth_state(auth_result)
	Firebase.Auth.save_auth(auth_result)

	print("[AuthManager] Signup successful")
	print("[AuthManager] UID: ", user_uid)

	signup_success.emit(auth_result)


func _on_signup_failed(code, message) -> void:
	print("[AuthManager] Signup failed: ", code, " - ", message)

	signup_failed.emit(message)


func _on_token_refresh_succeeded(auth_result: Dictionary) -> void:
	_set_auth_state(auth_result)
	Firebase.Auth.save_auth(auth_result)

	print("[AuthManager] Firebase token refreshed and saved.")

	var token := str(
		current_user.get(
			"idtoken",
			current_user.get("idToken", "")
		)
	)

	if not current_role.is_empty() and not token.is_empty():
		ActivityLogManager.initialize(
			user_uid,
			current_role,
			token
		)

func _on_logged_out() -> void:
	current_user.clear()
	user_uid = ""
	current_role = ""

	current_account_profile.clear()
	current_firebase_email = ""
	current_email_verified = false

	ActivityLogManager.initialize("", "", "")

	print("[AuthManager] Firebase logout completed.")


func _set_auth_state(auth_result: Dictionary) -> void:
	current_user = auth_result.duplicate(true)

	user_uid = str(
		auth_result.get(
			"localid",
			auth_result.get("localId", "")
		)
	)


func logout() -> void:

	# Remove offline authorization when the user explicitly logs out.
	OfflineSessionManager.clear_offline_session()

	StudentDataManager.deactivate_offline_session()

	if Firebase.Auth != null:
		Firebase.Auth.logout()
	else:
		current_user.clear()
		user_uid = ""
		current_role = ""


func get_uid() -> String:
	return user_uid


func is_logged_in() -> bool:
	return not user_uid.is_empty()

func get_user_role() -> String:
	var uid := get_uid()

	if uid.is_empty():
		print("[AuthManager] No UID available.")
		return ""

	var users = Firebase.Firestore.collection("users")
	var user_doc: FirestoreDocument = await users.get_doc(uid)

	if user_doc == null:
		print("[AuthManager] No user document found for UID: ", uid)
		return ""

	current_role = str(user_doc.get_value("role"))

	print("[AuthManager] User role: ", current_role)

	# Initialize ActivityLogManager after the role is retrieved.
	var token := str(
		current_user.get(
			"idtoken",
			current_user.get("idToken", "")
		)
	)

	if not current_role.is_empty() and not token.is_empty():
		ActivityLogManager.initialize(
			user_uid,
			current_role,
			token
		)
	else:
		push_warning(
			"[AuthManager] Activity logger not initialized. "
			+ "Role or Firebase token is missing."
		)

	return current_role


func refresh_account_profile() -> Dictionary:
	var uid := get_uid()

	if uid.is_empty():
		push_warning("[AuthManager] Cannot refresh profile. UID is empty.")
		return {}

	print("[AuthManager] Refreshing account profile...")

	var users = Firebase.Firestore.collection("users")
	var user_doc: FirestoreDocument = await users.get_doc(uid)

	if user_doc == null:
		push_warning("[AuthManager] User profile not found: " + uid)
		return {}

	# Retrieve the latest user profile.
	var profile := {
		"uid": uid,
		"first_name": str(user_doc.get_value("first_name")),
		"middle_initial": str(user_doc.get_value("middle_initial")),
		"last_name": str(user_doc.get_value("last_name")),
		"suffix": str(user_doc.get_value("suffix")),
		"id_number": str(user_doc.get_value("id_number")),
		"role": str(user_doc.get_value("role")),
		"email": current_firebase_email,
		"email_verified": current_email_verified
	}

	# Update the shared profile cache.
	current_account_profile = profile.duplicate(true)

	# Refresh the cached role.
	var latest_role := str(user_doc.get_value("role"))

	if not latest_role.is_empty():
		current_role = latest_role

	print("[AuthManager] Account profile refreshed.")
	print("[AuthManager] Name: ", profile["first_name"], " ", profile["last_name"])
	print("[AuthManager] Role: ", current_role)

	account_profile_refreshed.emit(current_account_profile)

	return current_account_profile


func get_account_status() -> String:
	var uid := get_uid()

	if uid.is_empty():
		return ""

	var users = Firebase.Firestore.collection("users")

	var user_doc: FirestoreDocument = await users.get_doc(uid)

	if user_doc == null:
		return ""

	return str(user_doc.get_value("status"))


func needs_password_change() -> bool:
	var uid := get_uid()

	if uid.is_empty():
		print("[AuthManager] Cannot check password setup. UID is empty.")
		return false

	var users = Firebase.Firestore.collection("users")
	var user_doc: FirestoreDocument = await users.get_doc(uid)

	if user_doc == null:
		print("[AuthManager] User document not found.")
		return false

	var value: Variant = user_doc.get_value("must_change_password")
	var required: bool = value == true

	print("[AuthManager] Must change password: ", required)

	return required

func get_account_school_year() -> String:
	var uid := get_uid()

	if uid.is_empty():
		return ""

	var users = Firebase.Firestore.collection("users")

	var user_doc: FirestoreDocument = await users.get_doc(uid)

	if user_doc == null:
		return ""

	return str(user_doc.get_value("school_year"))


# Request the latest account information from Firebase.
func refresh_email_verification_status() -> bool:
	if not is_logged_in():
		push_warning("[AuthManager] Cannot check email verification. No user logged in.")
		return false

	print("[AuthManager] Refreshing Firebase token before checking email...")

	Firebase.Auth.refresh_auth_token()

	var refresh_result: Array = await Firebase.Auth.token_refresh_completed

	if refresh_result.size() < 2 or not bool(refresh_result[0]):
		push_warning(
			"[AuthManager] Token refresh failed: "
			+ str(refresh_result)
		)
		return false

	print("[AuthManager] Token refreshed. Retrieving account information...")

	Firebase.Auth.get_user_data()

	var account_result: Array = await Firebase.Auth.userdata_request_completed

	if account_result.is_empty() or not bool(account_result[0]):
		push_warning(
			"[AuthManager] Could not retrieve Firebase account information: "
			+ str(account_result)
		)
		return false

	print("[AuthManager] Latest Firebase account information retrieved.")

	return true


# Request and wait for the latest email verification status.
func check_email_verified() -> bool:

	if not is_logged_in():
		push_warning("[AuthManager] Cannot check email verification. No user logged in.")
		return false

	print("[AuthManager] Checking Firebase email verification...")

	Firebase.Auth.get_user_data()

	var is_verified: bool = await email_verification_status_received

	print("[AuthManager] Email verification check completed: ", is_verified)

	return is_verified


# Receive the account information returned by Firebase.
func _on_userdata_received(userdata: FirebaseUserData) -> void:

	var is_verified: bool = userdata.email_verified
	var email := str(userdata.email)

	print("[AuthManager] Email: ", email)
	print("[AuthManager] Email verified: ", is_verified)

	email_verification_status_received.emit(is_verified)
	current_firebase_email = str(userdata.email)
	current_email_verified = userdata.email_verified
	account_data_received.emit(email, is_verified)


# Receive the result of a normal account verification email request.
func _on_account_verification_completed(
	success: bool,
	result: Dictionary
) -> void:

	print("[AuthManager] Account verification request completed.")
	print("[AuthManager] Success: ", success)
	print("[AuthManager] Result: ", result)

	email_verification_send_completed.emit(success, result)


func _on_password_change_completed(
	success: bool,
	result: Dictionary
) -> void:

	print("[AuthManager] Password change completed.")
	print("[AuthManager] Success: ", success)
	print("[AuthManager] Result: ", result)


# Send a verification email to the currently logged-in account.
func send_email_verification() -> Dictionary:

	if Firebase.Auth == null:
		return {
			"success": false,
			"error": "Firebase Authentication is unavailable."
		}

	if not is_logged_in():
		return {
			"success": false,
			"error": "No user is currently logged in."
		}

	if Firebase.Auth.is_busy:
		return {
			"success": false,
			"error": "Firebase is currently processing another request. Please wait."
		}

	var id_token := str(
		current_user.get(
			"idtoken",
			current_user.get("idToken", "")
		)
	)

	if id_token.is_empty():
		return {
			"success": false,
			"error": "Your Firebase session token is missing. Please log in again."
		}

	print("[AuthManager] Sending custom verification email through Atomix Worker.")

	var body := JSON.stringify({
		"callerIdToken": id_token
	})

	var headers := [
		"Content-Type: application/json"
	]

	var request_error := verification_email_request.request(
		AUTH_API_URL + "/send-own-verification-email",
		headers,
		HTTPClient.METHOD_POST,
		body
	)

	if request_error != OK:
		return {
			"success": false,
			"error": "Unable to send verification request."
		}

	var response: Array = await worker_email_request_completed

	var success: bool = response[0]
	var result: Dictionary = response[1]

	if success:
		print("[AuthManager] Custom verification email sent successfully.")

		return {
			"success": true,
			"result": result,
			"message": str(
				result.get("message", "Verification email sent successfully.")
			)
		}

	var error_message := str(
		result.get("message", "Failed to send verification email.")
	)

	print("[AuthManager] Verification email failed: ", error_message)

	return {
		"success": false,
		"error": error_message,
		"result": result
	}

func send_email_change_verification(new_email: String) -> Dictionary:

	new_email = new_email.strip_edges().to_lower()

	if Firebase.Auth == null:
		return {
			"success": false,
			"error": "Firebase Authentication is unavailable."
		}

	if not is_logged_in():
		return {
			"success": false,
			"error": "No user is currently logged in."
		}

	if new_email.is_empty():
		return {
			"success": false,
			"error": "Please enter your new email address."
		}

	if Firebase.Auth.is_busy:
		return {
			"success": false,
			"error": "Firebase is currently processing another request. Please wait."
		}

	print("[AuthManager] Requesting Firebase email-change verification for: ", new_email)

	Firebase.Auth.send_email_change_verification(new_email)

	var response: Array = await Firebase.Auth.credential_operation_completed

	if response.size() < 3:
		return {
			"success": false,
			"error": "Invalid response from Firebase."
		}

	var operation: String = str(response[0])
	var success: bool = response[1]
	var result: Dictionary = response[2]

	print("[AuthManager] Operation: ", operation)
	print("[AuthManager] Success: ", success)
	print("[AuthManager] Firebase result: ", result)

	if not success:
		var error_message := str(
			result.get("message", result.get("error", "Firebase failed to send the email."))
		)

		return {
			"success": false,
			"error": error_message,
			"result": result
		}

	return {
		"success": true,
		"result": result,
		"message": "Firebase verification email sent to " + new_email
	}


func _on_auth_api_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:

	pending_login = false

	# Check whether the HTTP request itself succeeded.
	if result != HTTPRequest.RESULT_SUCCESS:
		login_failed.emit("Unable to connect to the authentication server.")
		return

	# Convert the server response into a Dictionary.
	var response_text := body.get_string_from_utf8()
	var response_data = JSON.parse_string(response_text)

	if not response_data is Dictionary:
		login_failed.emit("Invalid response from authentication server.")
		return

	# Check the Worker's login result.
	if response_code != 200 or not response_data.get("success", false):
		login_failed.emit(
			str(response_data.get("message", "Invalid login credentials."))
		)
		return

	# Give the Firebase add-on the tokens returned by the Worker.
	var adopted: bool = Firebase.Auth.adopt_external_auth_result(response_data)

	if not adopted:
		login_failed.emit("Unable to establish the Firebase session.")


func get_firebase_api_key() -> String:
	if Firebase == null:
		push_error("[AuthManager] Firebase singleton is unavailable.")
		return ""

	var api_key := str(Firebase._config.get("apiKey", ""))

	if api_key.is_empty():
		push_error("[AuthManager] Firebase API key is not configured.")
		return ""

	return api_key

func _on_verification_email_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:

	var success := false
	var response_data: Dictionary = {}

	if result == HTTPRequest.RESULT_SUCCESS:
		var response_text := body.get_string_from_utf8()
		var parsed = JSON.parse_string(response_text)

		if parsed is Dictionary:
			response_data = parsed
			success = response_code == 200 and response_data.get("success", false)

	if not success and response_data.is_empty():
		response_data = {
			"message": "Unable to connect to the verification email server."
		}

	print("[AuthManager] Custom verification email HTTP response: ", response_code)
	print("[AuthManager] Result: ", response_data)

	worker_email_request_completed.emit(success, response_data)
