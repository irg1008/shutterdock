/** Enough to recognize someone you know, as in "a***@g***.com". */
export function hint(email: string) {
	const [name = "", domain = ""] = email.split("@");
	const end = domain.lastIndexOf(".");
	return `${name.slice(0, 1)}***@${domain.slice(0, 1)}***${domain.slice(end)}`;
}
