#!/usr/bin/env python3
"""
预处理 cpp 展开后的 DTS: 求值所有尖括号 <...> 内的 C 算术表达式。
保留 &label 引用原样, 只把数字/算术部分算出来。
"""
import ast
import operator
import re
import sys

# DTS 里常见的 32-bit cell 求值
BIN_OPS = {
    '|': operator.or_, '&': operator.and_,
    '<<': operator.lshift, '>>': operator.rshift,
    '+': operator.add, '-': operator.sub,
    '*': operator.mul, '/': operator.floordiv,
}

def eval_cell_expr(expr):
    """求值一个 cell 字符串（可能含 label 开头）"""
    expr = expr.strip()
    # 开头可能是 &label 或 label, 跳过不处理
    # 但 cell 可能格式:  label, num1, num2  或  &label num
    # 我们只处理纯数字/算术表达式部分, label 原样保留
    parts = []
    for chunk in expr.split(','):
        chunk = chunk.strip()
        # 检测是否以 & 或字母开头 (label), 原样保留
        if chunk.startswith('&') or re.match(r'^[a-zA-Z_]', chunk):
            parts.append(chunk)
            continue
        # 纯算术表达式 → 求值
        try:
            # 安全求值: 用 AST 只允许常量/二元运算/一元负号
            val = safe_eval(chunk)
            parts.append(str(val))
        except Exception:  # noqa: BLE001 - 算不了就原样返回（AST 安全求值失败属预期分支）
            # 算不了就原样返回
            parts.append(chunk)
    return ', '.join(parts)

def safe_eval(expr):
    """用 AST 安全求值 C 风格常量表达式"""
    # 统一一下: C 里 0x 前缀, Python 也支持
    tree = ast.parse(expr, mode='eval')
    return _eval_node(tree.body)

def _eval_node(node):
    if isinstance(node, ast.Constant):
        if isinstance(node.value, (int, float)):
            return node.value
    elif isinstance(node, ast.BinOp):
        op_map = {
            ast.BitOr: '|', ast.BitAnd: '&',
            ast.LShift: '<<', ast.RShift: '>>',
            ast.Add: '+', ast.Sub: '-',
            ast.Mult: '*', ast.Div: '/',
        }
        sym = op_map.get(type(node.op))
        if sym:
            return BIN_OPS[sym](_eval_node(node.left), _eval_node(node.right))
    elif isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
        return -_eval_node(node.operand)
    elif isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.UAdd):
        return _eval_node(node.operand)
    elif isinstance(node, ast.Expression):
        return _eval_node(node.body)
    raise ValueError(f"不能求值: {node}")

def transform(text):
    """替换所有 <...> 内的表达式"""
    def replacer(m):
        inner = m.group(1)
        # 按空白分割 cell
        cells = inner.split()
        result = []
        for cell in cells:
            # cell 可能含逗号, 单独处理
            evaluated = eval_cell_expr(cell)
            result.append(evaluated)
        return '<' + ' '.join(result) + '>'

    # 匹配 <...> 块 (不处理嵌套, DTS 里尖括号不嵌套)
    return re.sub(r'<([^<>]+)>', replacer, text)

if __name__ == '__main__':
    # [SIM115] 用 with 确保句柄及时关闭（非 CPython 实现 / ResourceWarning 严格模式）
    with open(sys.argv[1], encoding='utf-8') as f:
        src = f.read()
    dst = transform(src)
    with open(sys.argv[2], 'w', encoding='utf-8') as f:
        f.write(dst)
    print(f"求值完成 → {sys.argv[2]}")
