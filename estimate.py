from decimal import Decimal, ROUND_HALF_UP


D = Decimal
HOURS = 730
LINES = (
    ('Web EC2', D('7.59'), 3 * HOURS * D('0.0104')),
    ('Attached EBS', D('0.80'), 3 * 8 * D('0.08')),
    ('Unattached EBS', D('10.00'), D('0')),
    ('Public IPv4', D('7.30'), (3 + 3) * HOURS * D('0.005')),
    ('Unused NAT gateway', D('33.75'), D('0')),
    ('Load-test RDS', D('129.94'), D('0')),
    ('Shop RDS and storage', D('15.44'), HOURS * D('0.036') + 20 * D('0.23')),
    ('Excess backups', D('2.85'), D('0')),
    ('CloudWatch Logs', D('5.30'), 2 * (D('0.50') + D('0.03'))),
    ('Application Load Balancer', D('0'), HOURS * (D('0.0225') + D('0.008'))),
)


def usd(amount):
    return f'${amount.quantize(D("0.01"), rounding=ROUND_HALF_UP):,.2f}'


if __name__ == '__main__':
    print('AWS estimate | us-east-1 | 730 hours | on demand, pre-tax')
    print(f'{"Cost item":<29}{"Last month":>13}{"Next month":>13}')
    for label, before, after in LINES:
        print(f'{label:<29}{usd(before):>13}{usd(after):>13}')
    last = sum(line[1] for line in LINES)
    next_month = sum(line[2] for line in LINES)
    print(f'{"Total":<29}{usd(last):>13}{usd(next_month):>13}')
    print(f'Savings: {usd(last - next_month)} per month')
    assert last == D('212.97')
