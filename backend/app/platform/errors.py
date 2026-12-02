"""Consistent API errors: {"detail": {"code": ..., "message": ...}}."""

from fastapi import HTTPException


def api_error(status: int, code: str, message: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"code": code, "message": message})


def not_found(what: str = "Not found.") -> HTTPException:
    return api_error(404, "not_found", what)


def forbidden(message: str = "You do not have permission to do that.") -> HTTPException:
    return api_error(403, "forbidden", message)


def conflict(code: str, message: str) -> HTTPException:
    return api_error(409, code, message)


def invalid(code: str, message: str) -> HTTPException:
    return api_error(422, code, message)
