# Predictive Maintenance Bounties

A decentralized smart contract system for incentivizing accurate predictive maintenance models in EV charging infrastructure through conditional bounty payouts.

## Overview

This system creates a trustless incentive mechanism where model providers receive bounty payouts when their predictive alerts accurately match verified charger faults. The architecture consists of three core smart contracts working together to ensure transparency and fair compensation.

## System Architecture

### Core Contracts

#### 1. Anomaly Attestor (`anomaly-attestor.clar`)
**Purpose**: Model signal commitments

The Anomaly Attestor contract manages commitments from predictive maintenance models. Model providers submit cryptographic commitments of their anomaly predictions before faults are verified, ensuring temporal integrity and preventing post-hoc claims.

**Key Features**:
- Pre-commit anomaly predictions with timestamps
- Model provider registration and reputation tracking
- Signal metadata storage (confidence scores, affected chargers)
- Commitment verification and reveal mechanisms

#### 2. Fault Verifier (`fault-verifier.clar`)
**Purpose**: Correlates OCPP error/event codes

The Fault Verifier contract processes and validates actual charger faults by correlating OCPP (Open Charge Point Protocol) error codes and event logs. It serves as the ground truth mechanism for determining payout eligibility.

**Key Features**:
- OCPP error code registration and categorization
- Fault event recording with timestamps
- Correlation logic between predicted and actual faults
- Verification status tracking and attestation

#### 3. Bounty Pool (`bounty-pool.clar`)
**Purpose**: Conditional payouts to model providers

The Bounty Pool contract manages the treasury and executes conditional payouts based on verified correlations between predictions and actual faults. It implements the economic incentive layer of the system.

**Key Features**:
- Pool funding and balance management
- Payout calculation based on prediction accuracy
- Weighted rewards by confidence and timing
- Claim processing and distribution logic

## How It Works

1. **Prediction Phase**: Model providers submit anomaly predictions through the Anomaly Attestor, creating cryptographic commitments with timestamps and confidence scores.

2. **Verification Phase**: When charger faults occur, OCPP error codes are recorded in the Fault Verifier, which correlates them against existing predictions.

3. **Payout Phase**: The Bounty Pool calculates and distributes rewards to model providers whose predictions accurately matched verified faults, weighted by accuracy metrics.

## Use Cases

- **EV Infrastructure Operators**: Reduce downtime through early fault detection
- **ML Model Providers**: Monetize accurate predictive maintenance models
- **Research Institutions**: Access real-world validation data for model improvement
- **Insurance Providers**: Data-driven risk assessment for charging infrastructure

## Technical Requirements

- Clarinet CLI for development and testing
- Clarity smart contract language
- Understanding of OCPP protocol (for fault verification)
- Basic cryptography knowledge (for commitment schemes)

## Contract Interactions

```
Model Provider → Anomaly Attestor (commit prediction)
       ↓
Charger Fault → Fault Verifier (record OCPP codes)
       ↓
Fault Verifier → Anomaly Attestor (verify correlation)
       ↓
Bounty Pool → Model Provider (conditional payout)
```

## Development Setup

```bash
# Clone the repository
git clone <repository-url>
cd Predictive-Maintenance-Bounties

# Check contract syntax
clarinet check

# Run tests
clarinet test

# Deploy to devnet
clarinet integrate
```

## Security Considerations

- **Commitment Integrity**: Predictions are cryptographically committed before verification
- **Temporal Ordering**: Timestamps ensure predictions precede actual faults
- **Sybil Resistance**: Model provider registration and reputation tracking
- **Economic Security**: Bounded payout calculations prevent pool drainage

## Future Enhancements

- Multi-signature governance for parameter updates
- Reputation-weighted voting for dispute resolution
- Integration with decentralized oracle networks
- Cross-chain bounty pool aggregation

## License

MIT License - See LICENSE file for details

## Contributing

Contributions are welcome! Please submit pull requests with clear descriptions of changes and ensure all contracts pass `clarinet check` validation.

## Contact

For questions or collaboration opportunities, please open an issue in the repository.
