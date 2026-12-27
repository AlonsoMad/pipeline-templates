"""Funciones simples para el self-test (ruta pip)."""


def add(left: float, right: float) -> float:
    """Suma dos números."""
    return left + right


def divide(left: float, right: float) -> float:
    """Divide dos números; falla si el divisor es cero."""
    if right == 0:
        raise ValueError("división por cero")
    return left / right
