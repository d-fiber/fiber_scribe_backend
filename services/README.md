# fiber_scribe_services

The services of a scribe project: interfaces the routes read, implemented by classes marked
`@Service()`, which `scribe generate` creates in the order their constructors give, starts,
stops and hands out through one typed getter each, `Services.billing.invoice`.

```dart
@Service()
final class InvoiceServiceImpl extends ServiceImpl implements InvoiceService {
  InvoiceServiceImpl(this._payments);

  final PaymentService _payments;
}
```

The guide, with the options of `@Service`, the start and the stop, the tests and the errors,
is on the documentation site: [Services](https://docs.page/d-fiber/backend/services).
